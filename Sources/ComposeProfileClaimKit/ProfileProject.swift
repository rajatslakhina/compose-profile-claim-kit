/// How one service leans on another. Each kind makes compose refuse the project when the other service is
/// disabled by profiles ("depends on undefined service"), probed on Docker Compose 2.32.4.
public enum DependencyKind: String, Sendable, Hashable, CaseIterable {
    case dependsOn = "depends_on"
    case links
    /// `network_mode: service:<name>`.
    case networkMode = "network_mode"
    case volumesFrom = "volumes_from"
}

/// One service another one needs.
public struct ProfileDependency: Sendable, Hashable {
    public let service: String
    public let kind: DependencyKind
    /// `false` for `depends_on` with `required: false`: compose starts the dependent without it when the dependency
    /// is disabled.
    public let required: Bool
    public let line: Int
}

/// A service and the profiles that enable it.
public struct ProfileService: Sendable, Hashable {
    public let name: String
    /// `profiles:` as written, variables substituted; empty for a service that is always enabled.
    public let profiles: [String]
    public let dependencies: [ProfileDependency]
    /// The service uses `extends` (which can carry `profiles`) or a profile name this reader cannot know (a variable
    /// the conversation does not set, an empty name): nothing is said about it or about the project.
    public let isUnknown: Bool
    public let line: Int

    /// The service has at least one profile, so it starts only when one of them is enabled or it is targeted.
    public var isProfiled: Bool {
        !profiles.isEmpty
    }
}

/// What a compose file says about profiles: each service's profiles and dependencies, a schema error compose
/// refuses the whole file for, and the problems in the file.
public struct ProfileProject: Sendable, Hashable {
    public let services: [ProfileService]
    /// Compose refuses the whole file before reading any profile (`profiles: dev` is not a list, `profiles:` on a
    /// network): every command fails with this message.
    public let schemaError: String?
    /// Every problem in the file, in file order.
    public let problems: [ProfileProblemFinding]

    public func service(_ name: String) -> ProfileService? {
        services.first { $0.name == name }
    }

    /// Every profile name the file uses, sorted the way `docker compose config --profiles` prints them.
    public var profileNames: [String] {
        Array(Set(services.flatMap(\.profiles))).sorted()
    }

    enum Reading: Hashable {
        case project(ProfileProject)
        /// YAML this reader does not follow.
        case unfollowed(String)
        /// Not a compose file.
        case none
    }

    static func read(_ text: String, variables: Variables) -> Reading {
        let root: ComposeNode
        do {
            root = try ComposeYAML.parse(text)
        } catch {
            return .unfollowed(error.reason)
        }
        guard root["services"] != nil else { return .none }
        return .project(ProjectReader(variables: variables, lines: text.components(separatedBy: "\n")).read(root))
    }

    /// Whether a code block is a compose file.
    static func looksLikeCompose(_ text: String) -> Bool {
        text.components(separatedBy: "\n").contains { $0.hasPrefix("services:") }
    }
}
