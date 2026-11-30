/// What the conversation shows that decides which services its commands start: the compose file and the variables
/// (`COMPOSE_PROFILES` above all) compose reads.
public struct ProfileScene: Sendable, Hashable {
    /// The last compose file shown.
    public internal(set) var project: ProfileProject?
    var variables = Variables()
    /// The conversation is about compose profiles at all.
    public internal(set) var aboutProfiles = false
    /// The answer shows a compose file of its own.
    public internal(set) var answerShowsFile = false
    /// Problems in the answer's own last compose file and in the commands it gives, without lines the question
    /// already showed (an answer quotes the broken file to explain it).
    var answerProblems: [ProfileProblemFinding] = []

    public init() {}
}

enum BlockKind: Equatable {
    case compose
    case env
    case shell
    case other
    case prose
}

/// A block of the answer or the question, what kind it is, and the prose line before it.
struct ClassifiedBlock {
    let block: AnswerBlock
    let kind: BlockKind
    let lead: String
}

enum SceneReader {
    static func kind(of block: AnswerBlock, after prose: String) -> BlockKind {
        guard case let .code(info) = block.kind else { return .prose }
        let topLevel = block.lines.filter { $0.first.map { !$0.isWhitespace } == true }
        let foreign = ["apiVersion:", "kind:", "jobs:", "on:", "steps:"]
        if topLevel.contains(where: { line in foreign.contains { line.hasPrefix($0) } }) { return .other }
        if ProfileProject.looksLikeCompose(block.text) { return .compose }
        if ["env", "dotenv"].contains(String(info.prefix { !" :{".contains($0) })) || info.contains(".env")
            || (EnvFile.looksLikeEnvFile(block.lines) && prose.contains(".env")) {
            return .env
        }
        return .shell
    }

    static func classify(_ text: String) -> [ClassifiedBlock] {
        var previous = ""
        return AnswerBlocks.split(text).map { block in
            let kind = kind(of: block, after: previous)
            let lead = previous
            if kind == .prose { previous = block.lines.last { !$0.trimmed.isEmpty }?.folded ?? "" }
            return ClassifiedBlock(block: block, kind: kind, lead: lead)
        }
    }

    static let dockerWords = ["docker", "compose", "container", "containers", "docker-compose"]
    static let profileWords = ["--profile", "compose_profiles", "profiles:"]

    static func read(answer: String, context: String, earlier: ProfileScene?) -> ProfileScene {
        let answerBlocks = classify(answer)
        let contextBlocks = classify(context)
        var scene = ProfileScene()
        scene.variables = variables(contextBlocks + answerBlocks, earlier: earlier?.variables ?? Variables())
        let projects = { (blocks: [ClassifiedBlock]) -> [ProfileProject] in
            blocks.filter { $0.kind == .compose }.compactMap { block in
                if case let .project(project) = ProfileProject.read(block.block.text, variables: scene.variables) {
                    return project
                }
                return nil
            }
        }
        let answerProjects = projects(answerBlocks)
        scene.answerShowsFile = answerBlocks.contains { $0.kind == .compose }
        scene.project = (projects(contextBlocks) + answerProjects).last ?? earlier?.project
        let quoted = Set(contextBlocks.filter { $0.kind != .prose }.flatMap(\.block.lines).map(\.trimmed))
        // A problem the question's own file already has is quoted, not the answer's advice.
        let shown = Set(projects(contextBlocks).flatMap(\.problems).map { "\($0.problem):\($0.subject):\($0.detail)" })
        let fileProblems = (answerProjects.last?.problems ?? []).filter {
            !shown.contains("\($0.problem):\($0.subject):\($0.detail)")
        }
        scene.answerProblems = fileProblems + commandProblems(answerBlocks, quoted: quoted, scene: scene,
                                                              fileProblems: fileProblems)
        let folded = Sentences.plain(answer + "\n" + context)
        let showsCompose = (contextBlocks + answerBlocks).contains { $0.kind == .compose }
        let docker = showsCompose || Words.containsAny(folded, dockerWords)
        let profiled = scene.project?.services.contains(where: \.isProfiled) == true
            || Words.containsAny(folded, profileWords)
            || Words.containsAny(folded, ["profile", "profiles"]) && Words.contains(folded, "compose")
        scene.aboutProfiles = earlier?.aboutProfiles == true || docker && profiled
        return scene
    }

    /// Words in the prose line before a command block that say the block shows what not to do.
    static let failureLeads = ["fails", "fail", "error", "errors", "refuses", "won't work", "doesn't work",
                               "does not work", "instead of", "wrong", "broken", "don't", "do not", "avoid", "not"]

    /// Problems in the commands of the answer's own shell blocks: a block the question showed, or one the answer
    /// introduces as failing, is not the answer's advice.
    static func commandProblems(_ blocks: [ClassifiedBlock], quoted: Set<String>,
                                scene: ProfileScene, fileProblems: [ProfileProblemFinding]) -> [ProfileProblemFinding] {
        var problems: [ProfileProblemFinding] = []
        for item in blocks where item.kind == .shell && !Words.containsAny(item.lead, failureLeads) {
            for line in joined(item.block.lines) where !quoted.contains(line.trimmed) {
                guard let command = ComposeCommand.parse(line) else { continue }
                problems += self.problems(command, scene: scene, fileProblems: fileProblems)
            }
        }
        return problems
    }

    static func problems(_ command: ComposeCommand, scene: ProfileScene,
                         fileProblems: [ProfileProblemFinding]) -> [ProfileProblemFinding] {
        var problems: [ProfileProblemFinding] = []
        let finding = { (problem: ProfileProblem, detail: String) in
            ProfileProblemFinding(problem: problem, subject: command.text, line: 0, detail: detail,
                                  source: command.text)
        }
        if command.profileFlagAfterSubcommand {
            return [finding(.profileFlagAfterSubcommand, "unknown flag: --profile")]
        }
        for name in command.profileFlags where name.contains(",") {
            problems.append(finding(.commaInProfileFlag, name))
        }
        guard problems.isEmpty, let project = scene.project,
              case let .refused(message) = Activation.outcome(command, project: project, variables: scene.variables)
        else { return problems }
        // The file problem already says it: one mistake, one finding.
        let explained = fileProblems.contains { problem in
            if problem.problem == .profilesNotList || problem.problem == .profilesOutsideServices { return true }
            // A dependency problem's detail reads "web -> db (dev)".
            let target = String(problem.detail.split(separator: " ")[2])
            return message.contains("\"\(problem.subject)\" depends on undefined service \"\(target)\"")
                || message == "no such service: \(target)"
        }
        return explained ? [] : [finding(.refusedCommand, message)]
    }

    /// Lines with a trailing `\` joined to the next.
    static func joined(_ lines: [String]) -> [String] {
        var result: [String] = []
        var current = ""
        for line in lines {
            let trimmed = line.trimmed
            if trimmed.hasSuffix("\\") {
                current += String(trimmed.dropLast()).trimmed + " "
            } else {
                result.append(current + trimmed)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// `COMPOSE_PROFILES=...` said in prose: in a sentence about `.env` it is the `.env` value; anywhere else it may
    /// be set in a shell the conversation does not show, so what a plain command enables is not known.
    static func proseSettings(_ blocks: [ClassifiedBlock], into variables: inout Variables) {
        for item in blocks where item.kind == .prose {
            for sentence in Sentences.split(item.block.lines) {
                for span in Sentences.codeSpans(sentence) where span.trimmed.hasPrefix("COMPOSE_PROFILES=") {
                    let value = String(span.trimmed.dropFirst(17))
                    if sentence.contains(".env") && !sentence.lowercased().contains("shell") {
                        variables.dotEnv["COMPOSE_PROFILES"] = variables.dotEnv["COMPOSE_PROFILES"] ?? value
                    } else if Words.containsAny(sentence.folded, ["export", "shell", "set", "put", "add"])
                                && ComposeCommand.parse(span) == nil {
                        variables.uncertain.insert("COMPOSE_PROFILES")
                    }
                }
            }
        }
    }

    static func variables(_ blocks: [ClassifiedBlock], earlier: Variables) -> Variables {
        var variables = earlier
        proseSettings(blocks, into: &variables)
        for item in blocks {
            if item.kind == .env {
                for (name, value) in EnvFile.parse(item.block.lines) { variables.dotEnv[name] = value }
            } else if item.kind == .shell {
                let exports = item.block.lines.map(\.trimmed).filter { $0.hasPrefix("export ") }
                for (name, value) in EnvFile.parse(exports) { variables.shell[name] = value }
            }
        }
        return variables
    }
}
