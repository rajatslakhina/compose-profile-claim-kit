/// Something in a compose file, or in a command an answer gives, that compose refuses or that does not do what it
/// looks like where profiles are concerned. Settled against Docker Compose 2.32.4.
public enum ProfileProblem: String, Sendable, Hashable, CaseIterable {
    /// A service without profiles depends on (`depends_on`, `links`, `network_mode: service:`, `volumes_from`) a
    /// profiled one: compose refuses the project ("service \"web\" depends on undefined service \"db\"") for every
    /// command, `config` included, until that profile is enabled. `required: false` avoids it.
    case profiledDependency
    /// A profiled service depends on a service in other profiles only: enabling its own profile, or naming it on the
    /// command line, is refused until the dependency's profile is enabled too.
    case crossProfileDependency
    /// `profiles:` written as a string or a mapping: compose refuses the file ("profiles must be a list").
    case profilesNotList
    /// `profiles:` under a network, volume, secret or config: compose refuses the file ("Additional property profiles
    /// is not allowed"); only services take profiles.
    case profilesOutsideServices
    /// A command the answer gives that compose refuses on the conversation's file.
    case refusedCommand
    /// `--profile a,b`: the flag takes one name, so compose looks for a profile called `a,b` and enables nothing.
    /// Commas separate names only in `COMPOSE_PROFILES`.
    case commaInProfileFlag
    /// `--profile` after the subcommand (`docker compose up --profile debug`): compose stops with
    /// "unknown flag: --profile"; it is a flag of `docker compose` itself.
    case profileFlagAfterSubcommand

    /// Wrong as written, not only worth a second look.
    public var isWrong: Bool {
        self != .crossProfileDependency
    }

    /// The problem is in a command, not in the compose file.
    public var isCommandProblem: Bool {
        [.refusedCommand, .commaInProfileFlag, .profileFlagAfterSubcommand].contains(self)
    }
}

/// One problem and where it is.
public struct ProfileProblemFinding: Sendable, Hashable {
    public let problem: ProfileProblem
    /// The service, the top-level key, or the command.
    public let subject: String
    /// The line of the file the problem is on; 0 for a command.
    public let line: Int
    /// What the problem is about: the dependency, the flag value, compose's message.
    public let detail: String
    /// The source line or command, for telling a line the question showed from one the answer wrote.
    let source: String

    public init(problem: ProfileProblem, subject: String, line: Int, detail: String) {
        self.init(problem: problem, subject: subject, line: line, detail: detail, source: "")
    }

    init(problem: ProfileProblem, subject: String, line: Int, detail: String, source: String) {
        self.problem = problem
        self.subject = subject
        self.line = line
        self.detail = detail
        self.source = source
    }
}
