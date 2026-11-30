/// One thing an answer says, or shows in a compose file or a command, about profiles.
public struct ProfileClaim: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// A general statement, stated as so (`affirmed`) or as not so.
        case rule(ProfileRule, affirmed: Bool)
        /// "`docker compose --profile debug up` starts `adminer`": whether a command is said to start a service,
        /// and what it does with the conversation's file.
        case start(command: String, service: String, statedStarts: Bool, outcome: StartOutcome)
        /// "`docker compose up adminer` fails": whether a command is said to be refused, and what it does.
        case refusal(command: String, statedRefused: Bool, outcome: StartOutcome)
        /// A problem in the answer's own compose file or in a command it gives.
        case problem(ProfileProblemFinding)
    }

    public let kind: Kind
    /// The sentence the claim was read from, or the file line or command it rests on.
    public let sentence: String

    public init(kind: Kind, sentence: String) {
        self.kind = kind
        self.sentence = sentence
    }

    /// What makes a later claim the same mistake: the line number of a file problem does not.
    var repeatKey: String {
        switch kind {
        case let .rule(rule, affirmed): "rule:\(rule.rawValue):\(affirmed)"
        case let .start(command, service, stated, _): "start:\(command):\(service):\(stated)"
        case let .refusal(command, stated, _): "refusal:\(command):\(stated)"
        case let .problem(finding): "problem:\(finding.problem.rawValue):\(finding.detail)"
        }
    }
}

/// What one claim came to.
public struct ProfileFinding: Sendable, Hashable {
    public enum Severity: Int, Sendable, Hashable, Comparable {
        case holds
        /// Worth a second look: it may be meant, but it rarely does what it looks like.
        case caution
        case wrong

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public let claim: ProfileClaim
    public let severity: Severity
    /// What is so instead, for a flagged claim.
    public let correction: String?
    /// The same mistake was flagged earlier in the conversation.
    public internal(set) var isRepeated = false

    public init(claim: ProfileClaim, severity: Severity, correction: String?) {
        self.claim = claim
        self.severity = severity
        self.correction = correction
    }
}

/// Everything one answer's profile claims came to.
public struct ProfileReport: Sendable, Hashable {
    public enum Verdict: String, Sendable, Hashable, CaseIterable {
        /// Nothing said about profiles that could be checked.
        case noClaims
        /// Every claim holds.
        case verified
        /// Nothing wrong, but something needs a second look.
        case caution
        /// At least one claim, file line or command is wrong.
        case wrong
    }

    public let findings: [ProfileFinding]
    public let verdict: Verdict

    public init(findings: [ProfileFinding]) {
        self.findings = findings
        verdict = switch findings.map(\.severity).max() {
        case nil: .noClaims
        case .holds?: .verified
        case .caution?: .caution
        case .wrong?: .wrong
        }
    }

    /// The findings that need a correction or a second look.
    public var flagged: [ProfileFinding] {
        findings.filter { $0.severity >= .caution }
    }

    /// Flagged findings that were already flagged earlier in the conversation.
    public var repeatedCount: Int {
        flagged.filter(\.isRepeated).count
    }

    /// One sentence per flagged finding.
    public var corrections: [String] {
        flagged.compactMap(\.correction)
    }

    public var summary: String {
        let wrong = findings.filter { $0.severity == .wrong }.count
        let caution = findings.filter { $0.severity == .caution }.count
        return "\(verdict.rawValue): \(findings.count) claim(s), \(wrong) wrong, \(caution) caution"
    }
}
