/// The corrections people read.
enum Wording {
    static func correction(_ kind: ProfileClaim.Kind) -> String {
        switch kind {
        case let .rule(rule, _): self.rule(rule)
        case let .start(command, service, statedStarts, outcome):
            start(command: command, service: service, statedStarts: statedStarts, outcome: outcome)
        case let .refusal(command, _, outcome): refusal(command: command, outcome: outcome)
        case let .problem(finding): problem(finding)
        }
    }

    static func rule(_ rule: ProfileRule) -> String {
        switch rule.canonical(affirmed: true).0 {
        case .flagStartsOnlyProfile:
            "`--profile` adds services, it does not select them: services without `profiles` start with every "
                + "`--profile` too."
        case .targetNeedsProfile:
            "Naming a profiled service on the command line (`docker compose up adminer`, `docker compose run adminer`) "
                + "enables its profiles: no `--profile` is needed for that service itself."
        case .dependencyProfilesEnabled:
            "Compose enables only the named service's own profiles, never its dependencies': a dependency in another "
                + "profile is refused (\"no such service\") until its profile is enabled too, it shares a profile, "
                + "or the dependency is `required: false`."
        case .flagTakesList:
            "`--profile` takes one name: `--profile a,b` looks for a profile called `a,b`. Repeat the flag "
                + "(`--profile a --profile b`) or use `COMPOSE_PROFILES=a,b`."
        default:
            "Only services take `profiles`: on a network, volume, secret or config compose refuses the file "
                + "(\"Additional property profiles is not allowed\")."
        }
    }

    static func start(command: String, service: String, statedStarts: Bool, outcome: StartOutcome) -> String {
        switch outcome {
        case let .refused(message):
            return "On this file `\(command)` is refused (\"\(message)\"), so `\(service)` does not start. "
                + hint(message)
        case let .starts(services):
            let list = services.map { "`\($0)`" }.joined(separator: ", ")
            if statedStarts {
                return "On this file `\(command)` starts \(list), not `\(service)`: a profiled service starts only "
                    + "when one of its profiles is enabled or it is named on the command line."
            }
            return "On this file `\(command)` does start `\(service)` (it starts \(list)): services without "
                + "`profiles`, services in an enabled profile, named services and their dependencies all start."
        case .unknown:
            return "What `\(command)` starts depends on files this conversation does not show."
        }
    }

    static func refusal(command: String, outcome: StartOutcome) -> String {
        switch outcome {
        case let .refused(message):
            "On this file compose refuses `\(command)`: \"\(message)\". " + hint(message)
        case let .starts(services):
            "On this file compose accepts `\(command)`: it starts "
                + services.map { "`\($0)`" }.joined(separator: ", ") + "."
        case .unknown:
            "Whether compose accepts `\(command)` depends on files this conversation does not show."
        }
    }

    /// How to get past a refusal.
    static func hint(_ message: String) -> String {
        if message.hasPrefix("unknown flag") {
            return "`--profile` belongs to `docker compose` itself: write `docker compose --profile <name> up`."
        }
        if message.hasPrefix("no such service") {
            return "Naming a service enables only its own profiles: enable the dependency's profile too, give it a "
                + "profile the named service has, or make it `required: false`."
        }
        if message.contains("depends on undefined service") {
            return "Enable the dependency's profile as well, give it a profile the dependent shares (or none), or make "
                + "the dependency `required: false`."
        }
        return "Compose refuses the file before reading any profile."
    }

    static func problem(_ finding: ProfileProblemFinding) -> String {
        let detail = finding.detail
        switch finding.problem {
        case .profiledDependency:
            return "`\(finding.subject)` has no profiles but depends on a profiled service (\(detail)): compose "
                + "refuses the project (\"depends on undefined service\") for every command until that profile is "
                + "enabled. Remove the dependency's profile, enable it in `COMPOSE_PROFILES`, or use `required: false`."
        case .crossProfileDependency:
            return "`\(finding.subject)` depends on a service in other profiles (\(detail)): enabling only "
                + "`\(finding.subject)`'s profile, or naming it, is refused until the dependency's profile is enabled "
                + "too. Give the dependency a shared profile if they always run together."
        case .profilesNotList:
            return "`profiles:` must be a list (`profiles: [debug]`): compose refuses the file (\"\(detail)\")."
        case .profilesOutsideServices:
            return "Only services take `profiles`: compose refuses the file (\"\(detail)\")."
        case .refusedCommand:
            return "On this file compose refuses `\(finding.subject)`: \"\(detail)\". " + hint(detail)
        case .commaInProfileFlag:
            return "`--profile \(detail)` enables one profile named `\(detail)`, which no service has: repeat the flag "
                + "(`--profile " + detail.split(separator: ",").joined(separator: " --profile ")
                + "`) or use `COMPOSE_PROFILES=\(detail)`."
        case .profileFlagAfterSubcommand:
            return "`\(finding.subject)` stops with \"unknown flag: --profile\": the flag goes before the subcommand "
                + "(`docker compose --profile <name> up`)."
        }
    }
}
