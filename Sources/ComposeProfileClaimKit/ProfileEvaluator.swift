/// Judges claims: rules against what compose does, a stated start or refusal against what the command does with the
/// conversation's file, problems by what compose does with them.
struct ProfileEvaluator {
    func judge(_ claim: ProfileClaim) -> ProfileFinding {
        let holds: Bool
        switch claim.kind {
        case let .rule(rule, affirmed):
            holds = affirmed == rule.holds
        case let .start(_, service, statedStarts, outcome):
            holds = outcome.starts(service) == statedStarts
        case let .refusal(_, statedRefused, outcome):
            holds = statedRefused == !outcome.isStarting
        case let .problem(finding):
            return ProfileFinding(claim: claim, severity: finding.problem.isWrong ? .wrong : .caution,
                                  correction: Wording.problem(finding))
        }
        return ProfileFinding(claim: claim, severity: holds ? .holds : .wrong,
                              correction: holds ? nil : Wording.correction(claim.kind))
    }
}

extension StartOutcome {
    /// The command gets as far as starting containers.
    var isStarting: Bool {
        if case .starts = self { return true }
        return false
    }
}

/// Reads an answer's claims about compose profiles and judges each against what Docker Compose does and the compose
/// file the conversation shows.
public struct ProfileClaimChecker: Sendable {
    public let reader: ProfileClaimReader

    public init() {
        reader = ProfileClaimReader()
    }

    /// What the answer and its context (the question, earlier turns) show.
    public func scene(for text: String, context: String = "") -> ProfileScene {
        SceneReader.read(answer: text, context: context, earlier: nil)
    }

    public func claims(in text: String, context: String = "") -> [ProfileClaim] {
        reader.claims(in: text, scene: scene(for: text, context: context))
    }

    public func judge(_ claim: ProfileClaim) -> ProfileFinding {
        ProfileEvaluator().judge(claim)
    }

    public func check(_ text: String, context: String = "") -> ProfileReport {
        check(text, context: context, earlier: nil).report
    }

    /// What a command does with a compose file: the services it starts, or compose's refusal.
    public func outcome(of command: String, composeFile: String, dotEnv: String = "") -> StartOutcome {
        let variables = Variables(dotEnv: EnvFile.parse(dotEnv.components(separatedBy: "\n")))
        guard let command = ComposeCommand.parse(command),
              case let .project(project) = ProfileProject.read(composeFile, variables: variables) else {
            return .unknown
        }
        return Activation.outcome(command, project: project, variables: variables)
    }

    func check(_ text: String, context: String,
               earlier: ProfileScene?) -> (report: ProfileReport, scene: ProfileScene) {
        let scene = SceneReader.read(answer: text, context: context, earlier: earlier)
        let findings = reader.claims(in: text, scene: scene).map(ProfileEvaluator().judge)
        return (ProfileReport(findings: findings), scene)
    }
}

/// Checks the answers of one conversation in turn: a compose file or `.env` shown in an earlier answer still counts
/// for a later one, and a mistake stated again after it was flagged is marked as repeated.
public actor ProfileLedger {
    public struct Statistics: Sendable, Hashable {
        public var reviews = 0
        public var claims = 0
        public var flagged = 0
        public var repeated = 0
    }

    public nonisolated let checker: ProfileClaimChecker
    public private(set) var statistics = Statistics()
    private var scene: ProfileScene?
    private var flaggedBefore: Set<String> = []

    public init(checker: ProfileClaimChecker = ProfileClaimChecker()) {
        self.checker = checker
    }

    public func review(_ text: String, context: String = "") -> ProfileReport {
        let (report, scene) = checker.check(text, context: context, earlier: scene)
        self.scene = scene
        let findings = report.findings.map { finding in
            var marked = finding
            if finding.severity >= .caution, flaggedBefore.contains(finding.claim.repeatKey) {
                marked.isRepeated = true
            }
            return marked
        }
        let marked = ProfileReport(findings: findings)
        flaggedBefore.formUnion(marked.flagged.map(\.claim.repeatKey))
        statistics.reviews += 1
        statistics.claims += marked.findings.count
        statistics.flagged += marked.flagged.count
        statistics.repeated += marked.repeatedCount
        return marked
    }

    /// Starts a new conversation.
    public func forget() {
        scene = nil
        flaggedBefore = []
    }
}
