/// Reads a compose file's profiles and the dependencies between its services.
struct ProjectReader {
    let variables: Variables
    let lines: [String]

    /// Top-level keys whose entries do not take `profiles:`.
    static let resourceSections = ["networks", "volumes", "secrets", "configs"]

    /// The text with variables substituted, or `nil` when it uses one the conversation does not set (compose would
    /// take it from an unseen shell) or one this reader does not follow.
    func resolve(_ text: String) -> String? {
        guard let result = try? Interpolation.resolve(text, variables), result.unknown.isEmpty else { return nil }
        return result.value
    }

    func line(_ number: Int) -> String {
        number > 0 && number <= lines.count ? lines[number - 1].trimmed : ""
    }

    func read(_ root: ComposeNode) -> ProfileProject {
        var problems: [ProfileProblemFinding] = []
        var errors: [String] = []
        var services: [ProfileService] = []
        for entry in root["services"]?.entries ?? [] {
            let (service, error) = self.service(entry)
            services.append(service)
            if let error {
                errors.append(error.message)
                problems.append(ProfileProblemFinding(problem: .profilesNotList, subject: entry.key, line: error.line,
                                                      detail: error.message, source: line(error.line)))
            }
        }
        for section in Self.resourceSections {
            for entry in root[section]?.entries ?? [] {
                guard let profiles = entry.value.entry("profiles") else { continue }
                let error = "\(section).\(entry.key) Additional property profiles is not allowed"
                errors.append(error)
                problems.append(ProfileProblemFinding(problem: .profilesOutsideServices, subject: entry.key,
                                                      line: profiles.line, detail: error,
                                                      source: line(profiles.line)))
            }
        }
        problems += dependencyProblems(services)
        let ordered = problems.enumerated().sorted { ($0.element.line, $0.offset) < ($1.element.line, $1.offset) }
        return ProfileProject(services: services, schemaError: errors.first, problems: ordered.map(\.element))
    }

    /// A service, and the schema error its `profiles:` gives when it is not a list.
    func service(_ entry: ComposeEntry) -> (ProfileService, (message: String, line: Int)?) {
        let value = entry.value
        var unknown = value.entry("extends") != nil
        var profiles: [String] = []
        var error: (message: String, line: Int)?
        if let section = value.entry("profiles") {
            switch section.value {
            case let .list(items):
                for item in items {
                    guard let text = item.text, let name = resolve(text), !name.isEmpty else {
                        unknown = true
                        continue
                    }
                    profiles.append(name)
                }
            case .scalar, .map:
                error = ("services.\(entry.key).profiles must be a list", section.line)
            case .null:
                break
            }
        }
        let service = ProfileService(name: entry.key, profiles: profiles, dependencies: dependencies(value),
                                     isUnknown: unknown, line: entry.line)
        return (service, error)
    }

    /// Every service this one leans on, in the order compose checks them.
    func dependencies(_ service: ComposeNode) -> [ProfileDependency] {
        var found: [ProfileDependency] = []
        if let section = service.entry("depends_on") {
            if let entries = section.value.entries {
                for entry in entries {
                    let required = entry.value["required"]?.text.map { $0.lowercased() != "false" } ?? true
                    found.append(ProfileDependency(service: entry.key, kind: .dependsOn, required: required,
                                                   line: entry.line))
                }
            } else {
                found += listed(section, kind: .dependsOn) { $0 }
            }
        }
        if let section = service.entry("links") {
            found += listed(section, kind: .links) { String($0.prefix { $0 != ":" }) }
        }
        if let mode = service.entry("network_mode"), let text = mode.value.text, text.hasPrefix("service:") {
            found.append(ProfileDependency(service: String(text.dropFirst(8)), kind: .networkMode, required: true,
                                           line: mode.line))
        }
        if let section = service.entry("volumes_from") {
            found += listed(section, kind: .volumesFrom) { text in
                text.hasPrefix("container:") ? "" : String(text.prefix { $0 != ":" })
            }
        }
        return found
    }

    /// The services a list section names; an item naming no service (a `container:` source) is left out.
    func listed(_ section: ComposeEntry, kind: DependencyKind, name: (String) -> String) -> [ProfileDependency] {
        var searchFrom = section.line
        // A flow list (`depends_on: [db]`) keeps its items on the key's line.
        let flow = line(section.line).contains("[")
        var found: [ProfileDependency] = []
        for node in section.value.items ?? [] {
            guard let text = node.text else { continue }
            searchFrom = flow ? section.line : itemLine(text, after: searchFrom)
            let service = name(text)
            if !service.isEmpty {
                found.append(ProfileDependency(service: service, kind: kind, required: true, line: searchFrom))
            }
        }
        return found
    }

    /// The profiles `COMPOSE_PROFILES` enables in the conversation's shell or `.env`; `nil` when it is not set.
    var defaultProfiles: Set<String>? {
        variables.value("COMPOSE_PROFILES").map { Activation.split($0) }
    }

    /// Dependencies compose refuses: a service without profiles on a profiled one (unless the conversation's
    /// `COMPOSE_PROFILES` enables it), and a profiled service on one that shares none of its profiles.
    func dependencyProblems(_ services: [ProfileService]) -> [ProfileProblemFinding] {
        var problems: [ProfileProblemFinding] = []
        let active = defaultProfiles ?? []
        for service in services where !service.isUnknown {
            for dependency in service.dependencies where dependency.required {
                guard let target = services.first(where: { $0.name == dependency.service }), !target.isUnknown,
                      target.isProfiled else { continue }
                let detail = "\(service.name) -> \(target.name) (\(target.profiles.joined(separator: ", ")))"
                if !service.isProfiled {
                    guard !active.contains("*"), active.isDisjoint(with: target.profiles),
                          !variables.uncertain.contains("COMPOSE_PROFILES") else { continue }
                    problems.append(ProfileProblemFinding(problem: .profiledDependency, subject: service.name,
                                                          line: dependency.line, detail: detail,
                                                          source: line(dependency.line)))
                } else if Set(service.profiles).isDisjoint(with: target.profiles) {
                    problems.append(ProfileProblemFinding(problem: .crossProfileDependency, subject: service.name,
                                                          line: dependency.line, detail: detail,
                                                          source: line(dependency.line)))
                }
            }
        }
        return problems
    }

    /// The line of a list item: the first line after `after` that holds it.
    func itemLine(_ text: String, after: Int) -> Int {
        for number in (after + 1)...max(after + 1, lines.count) where number <= lines.count
            && lines[number - 1].contains(text) {
            return number
        }
        return after
    }
}
