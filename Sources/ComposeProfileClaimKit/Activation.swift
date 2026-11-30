/// What a command does with a compose file: the containers it starts, or compose's refusal.
public enum StartOutcome: Sendable, Hashable {
    /// The services the command starts, in file order.
    case starts([String])
    /// Compose stops before any container runs, with this message.
    case refused(String)
    /// The file or the command leans on something this kit does not follow.
    case unknown

    /// Whether `service` gets a container; `nil` when the outcome is unknown.
    public func starts(_ service: String) -> Bool? {
        switch self {
        case let .starts(services): services.contains(service)
        case .refused: false
        case .unknown: nil
        }
    }
}

/// How Docker Compose 2.32.4 turns profiles into containers, in two stages (probed with `config --services` and
/// `up` on real containers):
/// 1. It loads the project with the enabled profiles: `--profile` flags if any (they replace `COMPOSE_PROFILES`),
///    else `COMPOSE_PROFILES` (the shell's, else `.env`'s), `*` for all. Services without profiles are always enabled.
///    An enabled service with a required dependency on a disabled one is refused ("depends on undefined service").
/// 2. Each service named on the command line enables its own profiles (not its dependencies'). The named services and
///    their dependencies start; a dependency still disabled is refused ("no such service"), even when its container
///    is already running and with `--no-deps`.
enum Activation {
    /// The names in a `COMPOSE_PROFILES` value; compose splits it at commas only.
    static func split(_ value: String) -> Set<String> {
        Set(value.split(separator: ",", omittingEmptySubsequences: true).map(String.init))
    }

    /// The profiles a command enables; `nil` when they come from somewhere the conversation does not show.
    static func profiles(_ command: ComposeCommand, variables: Variables) -> Set<String>? {
        let names: Set<String>
        if !command.profileFlags.isEmpty {
            names = Set(command.profileFlags)
        } else if let inline = command.inlineProfiles {
            names = split(inline)
        } else if command.readsOtherEnvFile || variables.uncertain.contains("COMPOSE_PROFILES") {
            return nil
        } else {
            names = variables.value("COMPOSE_PROFILES").map(split) ?? []
        }
        return names.contains { $0.contains { $0.isWhitespace } } ? nil : names
    }

    static func enabled(_ service: ProfileService, _ profiles: Set<String>) -> Bool {
        !service.isProfiled || profiles.contains("*") || !profiles.isDisjoint(with: service.profiles)
    }

    static func outcome(_ command: ComposeCommand, project: ProfileProject, variables: Variables) -> StartOutcome {
        if command.profileFlagAfterSubcommand { return .refused("unknown flag: --profile") }
        guard ["up", "run"].contains(command.subcommand), !command.readsOtherFiles else { return .unknown }
        if let error = project.schemaError { return .refused(error) }
        guard !project.services.contains(where: \.isUnknown),
              let active = profiles(command, variables: variables) else { return .unknown }
        let loaded = project.services.filter { enabled($0, active) }
        for service in loaded {
            for dependency in service.dependencies where dependency.required {
                guard let target = project.service(dependency.service) else { return .unknown }
                if !enabled(target, active) {
                    return .refused("service \"\(service.name)\" depends on undefined service \"\(target.name)\": "
                        + "invalid compose project")
                }
            }
        }
        guard !command.targets.isEmpty else {
            return command.subcommand == "up" ? .starts(loaded.map(\.name)) : .unknown
        }
        guard command.targets.allSatisfy({ project.service($0) != nil }) else { return .unknown }
        return started(command, project: project, active: active, loaded: loaded)
    }

    /// Stage 2: the named services widen the profiles, then they and their dependencies start.
    static func started(_ command: ComposeCommand, project: ProfileProject, active: Set<String>,
                        loaded: [ProfileService]) -> StartOutcome {
        let widened = active.union(command.targets.compactMap(project.service).flatMap(\.profiles))
        let enabledNow = Set(project.services.filter { enabled($0, widened) || command.targets.contains($0.name) }
            .map(\.name))
        var started: [String] = []
        var queue = command.targets
        while !queue.isEmpty {
            let name = queue.removeFirst()
            guard !started.contains(name), let service = project.service(name) else { continue }
            started.append(name)
            for dependency in service.dependencies {
                guard project.service(dependency.service) != nil else { return .unknown }
                if enabledNow.contains(dependency.service) {
                    if !command.noDeps { queue.append(dependency.service) }
                } else if dependency.required {
                    return .refused("no such service: \(dependency.service)")
                }
            }
        }
        // A service the widening enabled but nothing starts: whether compose checks its dependencies is unprobed.
        let loadedNames = Set(loaded.map(\.name))
        for service in project.services where enabledNow.contains(service.name) && !started.contains(service.name)
            && !loadedNames.contains(service.name) {
            if service.dependencies.contains(where: { $0.required && !enabledNow.contains($0.service) }) {
                return .unknown
            }
        }
        return .starts(project.services.map(\.name).filter(started.contains))
    }
}
