/// Reads what a clause says a command does with the conversation's file: which services it starts ("`docker compose
/// --profile debug up` also starts `adminer`", "`adminer` won't start unless you pass `--profile debug`", "Run
/// `docker compose up adminer` to start it with `db`") and whether compose refuses it ("`docker compose up adminer`
/// fails").
enum StartReader {
    static let startPhrases = ["starts", "start", "started", "starting", "brings up", "bring up", "brought up",
                               "comes up", "come up", "launches", "launch", "launched", "spins up", "spin up",
                               "spun up", "runs", "is run", "are run", "gets started", "get started", "boots"]
    static let skipPhrases = ["skips", "skip", "skipped", "leaves out", "left out", "ignores", "ignored", "excludes",
                              "excluded", "omits", "omitted"]
    /// Words just before the verb that mean it does not happen: "refuses to start".
    static let blockers = ["refuses to", "refuse to", "fails to", "fail to", "unable to", "too late to"]
    /// Where the services a verb takes end: "starts `web` and leaves `adminer` off".
    static let objectStops = ["still", "then", "leaves", "leave", "keeps", "keep", "stays", "stay", "remains", "remain",
                              "while",
                              "whereas", "unless", ":", "if", "when", "because", "since", "so", "but", "except",
                              "not", "without", "which", "until", "after", "before", "once", "with", "by", "using",
                              "via", "on", "under", "is", "are", "won't", "doesn't", "don't", "isn't", "aren't"]
    /// Words that make a clause state nothing about what starts.
    static let excluded = ["avoid", "prevent", "instead of", "rather than", "unlike", "except", "apart from",
                           "other than", "excluding", "besides", "compared", "whether", "either", "neither",
                           "starting with", "starting from", "to start with", "restart", "restarts"]
    static let refusalPhrases = ["fails", "fail", "failed", "errors out", "errors", "is refused", "refuses",
                                 "gives an error", "throws an error", "returns an error", "exits with an error",
                                 "stops with an error", "breaks"]
    /// A failure at run time (a job's exit code, a dependency that never gets healthy): the file and the command
    /// do not decide it, so "`docker compose up` fails" there says nothing about whether compose refuses the command.
    static let runtimeWords = ["non-zero", "nonzero", "exit code", "exits with", "exit 1", "didn't complete",
                               "did not complete", "unhealthy", "healthcheck", "health check", "healthy",
                               "dependency failed", "failing dependency", "service_healthy",
                               "service_completed_successfully", "crashes", "crashed"]
    static let worksPhrases = ["is enough", "is all you need", "works", "work", "succeeds", "runs fine", "works fine",
                               "starts fine", "runs cleanly",
                               "goes through"]

    enum CandidateKind {
        case full(ComposeCommand)
        /// `--profile debug`: enables profiles for a plain `up`.
        case flag([String])
        /// `COMPOSE_PROFILES=debug`.
        case env(String)
    }

    /// A command the clause names, and where.
    struct Candidate {
        let kind: CandidateKind
        let position: String.Index
        /// "without `--profile debug`".
        let withoutBefore: Bool
    }

    static func candidates(_ scan: Scan) -> [Candidate] {
        scan.codes.compactMap { code in
            let text = code.code.trimmed
            let before = String(scan.plain[..<code.range.lowerBound]).trimmed
            let without = before.hasSuffix("without") || before.hasSuffix("even without")
            if let command = ComposeCommand.parse(text), !command.subcommand.isEmpty {
                return Candidate(kind: .full(command), position: code.range.lowerBound, withoutBefore: without)
            }
            if text.hasPrefix("--profile"), let command = ComposeCommand.parse("docker compose " + text + " up") {
                return Candidate(kind: .flag(command.profileFlags), position: code.range.lowerBound,
                                 withoutBefore: without)
            }
            if text.hasPrefix("COMPOSE_PROFILES=") {
                return Candidate(kind: .env(String(text.dropFirst(17))), position: code.range.lowerBound,
                                 withoutBefore: without)
            }
            return nil
        }
    }

    /// The one command a clause is about, built from its spans: a full command takes a flag or variable named next
    /// to it ("with `--profile debug`, `docker compose up` ..."); spans alone make a plain `docker compose up`. A flag
    /// after "without" is left out. `nil` when the clause names two commands or none.
    /// The command a clause is about, where it starts, and the profiles a "without" leaves out of it.
    struct Found {
        let command: ComposeCommand
        let position: String.Index
        let gatedOut: [String]
        /// The full command as written, before spans next to it were merged in.
        let original: ComposeCommand
    }

    static func command(_ candidates: [Candidate]) -> Found? {
        let fulls = candidates.filter { if case .full = $0.kind { true } else { false } }
        guard fulls.count <= 1, !candidates.isEmpty else { return nil }
        var flags: [String] = []
        var removed: [String] = []
        var env: String?
        for candidate in candidates {
            switch candidate.kind {
            case let .flag(names) where candidate.withoutBefore: removed += names
            case let .flag(names): flags += names
            case let .env(value): env = value
            case .full: break
            }
        }
        if case let .full(command)? = fulls.first?.kind {
            guard command.profileFlags.isEmpty || flags.isEmpty, command.inlineProfiles == nil || env == nil,
                  !fulls[0].withoutBefore else { return nil }
            let profiles = command.profileFlags.isEmpty ? flags : command.profileFlags
            return Found(command: rebuilt(command, profiles: profiles, env: command.inlineProfiles ?? env),
                         position: fulls[0].position, gatedOut: removed, original: command)
        }
        guard let first = candidates.first else { return nil }
        var text = env.map { "COMPOSE_PROFILES=\($0) " } ?? ""
        text += "docker compose" + flags.map { " --profile \($0)" }.joined() + " up"
        return ComposeCommand.parse(text).map {
            Found(command: $0, position: first.position, gatedOut: removed, original: $0)
        }
    }

    static func rebuilt(_ command: ComposeCommand, profiles: [String], env: String?) -> ComposeCommand {
        guard profiles != command.profileFlags || env != command.inlineProfiles else { return command }
        var text = env.map { "COMPOSE_PROFILES=\($0) " } ?? ""
        text += "docker compose" + profiles.map { " --profile \($0)" }.joined() + " " + command.subcommand
        text += command.noDeps ? " --no-deps" : ""
        text += command.targets.map { " " + $0 }.joined()
        return ComposeCommand(text: text, subcommand: command.subcommand, profileFlags: profiles, inlineProfiles: env,
                              targets: command.targets, profileFlagAfterSubcommand: false, noDeps: command.noDeps,
                              readsOtherFiles: command.readsOtherFiles, readsOtherEnvFile: command.readsOtherEnvFile)
    }

    static func claims(_ scan: Scan, scene: ProfileScene) -> [ProfileClaim.Kind] {
        guard let project = scene.project, !scan.contains(excluded) else { return [] }
        let candidates = candidates(scan)
        guard let found = command(candidates) else { return [] }
        if let starts = starts(scan, project: project, found: found, scene: scene) { return starts }
        return refusal(scan, found: found, scene: scene).map { [$0] } ?? []
    }

    static func starts(_ scan: Scan, project: ProfileProject, found: Found,
                       scene: ProfileScene) -> [ProfileClaim.Kind]? {
        let (command, commandPosition, gatedOut) = (found.command, found.position, found.gatedOut)
        guard let (verb, phrase) = scan.match(startPhrases + skipPhrases), !scan.hypothetical(before: verb),
              let turned = scan.turned(at: verb, words: phrase) else { return nil }
        let services = scan.codes.filter { project.service($0.code.trimmed) != nil }
        let stop = scan.first(of: objectStops, from: scan.plain.index(after: verb))
        let commandAfter = commandPosition > verb ? commandPosition : nil
        let end = [stop, commandAfter].compactMap { $0 }.min() ?? scan.plain.endIndex
        let object = services.filter { $0.range.lowerBound > verb && $0.range.lowerBound < end }
        let subject = services.filter { $0.range.lowerBound < verb }
        let named = (object.isEmpty ? subject : object).map(\.code.trimmed)
        guard !named.isEmpty else { return nil }
        let before = String(scan.plain[..<verb]).trimmed
        let blocked = blockers.contains { before.hasSuffix($0) }
        var negative = (turned != skipPhrases.contains(phrase)) != blocked
        var used = command
        // Gates: "doesn't start unless you pass X", "starts only with X", "won't start without X".
        let between = commandAfter.map { String(scan.plain[verb..<$0]) } ?? ""
        if Words.contains(between, "unless") || !gatedOut.isEmpty && negative {
            guard negative else { return nil }
            negative = false
            if !gatedOut.isEmpty { used = rebuilt(command, profiles: command.profileFlags + gatedOut, env: nil) }
        } else if commandAfter != nil, Words.contains(String(scan.plain[..<commandPosition]), "only") {
            guard !negative else { return nil }
        }
        let outcome = Activation.outcome(used, project: project, variables: scene.variables)
        guard outcome != .unknown else { return nil }
        var stated = named.map { (service: $0, starts: !negative) }
        // "`docker compose up` starts only `web` and `api`": every other service is said not to start.
        if exclusive(scan, verb: verb, phrase: phrase), !negative, !object.isEmpty {
            stated += project.services.map(\.name).filter { !named.contains($0) }.map { (service: $0, starts: false) }
        }
        return stated.map { .start(command: used.text, service: $0.service, statedStarts: $0.starts, outcome: outcome) }
    }

    /// Words that make "only" leave room for more: "only `adminer` and its dependencies".
    static let openEnded = ["dependenc", "depend", "plus", "along", "with", "unprofiled", "default", "core", "always",
                            "other", "others", "rest", "everything", "too", "also", "as well", "services", "profile",
                            "profiles", "dependency", "dependencies", "etc"]

    /// "only" right before or after the verb, in a clause that names services and nothing open-ended.
    static func exclusive(_ scan: Scan, verb: String.Index, phrase: String) -> Bool {
        let before = String(scan.plain[..<verb]).trimmed
        let after = String(scan.plain[verb...].dropFirst(phrase.count)).trimmed
        guard before.hasSuffix(" only") || after.hasPrefix("only ") else { return false }
        return !Words.containsAny(scan.clause.prose, openEnded) && !scan.clause.prose.contains("dependenc")
    }

    /// "`docker compose up adminer` fails": the command comes first and the verb follows it, with no other code
    /// between them and no condition after.
    static func refusal(_ scan: Scan, found: Found, scene: ProfileScene) -> ProfileClaim.Kind? {
        // "fails unless you add `--profile dev`" is about the command without the flag.
        let command = Words.contains(scan.plain, "unless") ? found.original : found.command
        let commandPosition = found.position
        guard let project = scene.project,
              let (verb, phrase) = scan.match(refusalPhrases + worksPhrases, from: commandPosition),
              !scan.hypothetical(before: verb), let turned = scan.turned(at: verb, words: phrase),
              !scan.codes.contains(where: { $0.range.lowerBound > commandPosition && $0.range.lowerBound < verb }),
              scan.match(["if", "when"], from: verb) == nil, profileCondition(scan, after: verb),
              !Words.containsAny(scan.plain, runtimeWords) else { return nil }
        let outcome = Activation.outcome(command, project: project, variables: scene.variables)
        guard outcome != .unknown else { return nil }
        let failing = refusalPhrases.contains(phrase)
        return .refusal(command: command.text, statedRefused: failing != turned, outcome: outcome)
    }

    /// "fails unless you also pass `--profile tools`" still says the command as written fails; an "unless" about
    /// anything else ("unless `db` is healthy") leaves it unsaid.
    static func profileCondition(_ scan: Scan, after verb: String.Index) -> Bool {
        guard let unless = scan.first(of: ["unless"], from: verb) else { return true }
        let rest = String(scan.plain[unless...])
        return Words.containsAny(rest, ["--profile", "compose_profiles", "profile"])
    }
}
