/// Reads what an answer says about compose profiles: general statements, what a command starts or whether compose
/// refuses it on the conversation's file, and the problems of the answer's own compose file and commands.
public struct ProfileClaimReader: Sendable {
    public init() {}

    /// Sentences about other tools, where "profile" means something else (an AWS or Spring profile, a shell
    /// profile, a profiler), or about Swarm, which ignores compose profiles.
    static let elsewhere = ["aws", "aws_profile", "spring", "spring.profiles", "maven", "gradle", "chrome",
                            "firefox", "browser", "powershell", "bash_profile", ".bash_profile", ".profile",
                            "zprofile", ".zprofile", "kubectl", "kubernetes", "k8s", "helm", "skaffold", "terraform",
                            "ansible", "npm", "profiler", "profiling", "instruments", "xcode", "ssh", "intellij",
                            "vscode", "vs code", "docker run", "podman", "swarm", "stack deploy", "docker stack",
                            "tox", "pytest", "conda", "firebase", "azure", "gcloud", "dbt", "rails", "django",
                            "devcontainer", "dev container", "tilt", "nomad"]

    public func claims(in text: String, scene: ProfileScene) -> [ProfileClaim] {
        guard scene.aboutProfiles else { return [] }
        var claims = scene.answerProblems.map { ProfileClaim(kind: .problem($0), sentence: $0.source) }
        for block in AnswerBlocks.split(text) where block.kind == .prose {
            for sentence in Sentences.split(Self.readable(block.lines)) where !sentence.hasSuffix("?")
                && !Self.isElsewhere(sentence) {
                for problem in Self.proseCommandProblems(sentence, scene: scene)
                    where !claims.contains(where: { $0.sentence == problem.source }) {
                    claims.append(ProfileClaim(kind: .problem(problem), sentence: problem.source))
                }
                claims += self.claims(sentence: sentence, scene: scene)
            }
        }
        return claims
    }

    /// Words that say a command in the sentence is shown as a mistake.
    static let mistakeWords = ["fails", "fail", "error", "errors", "refuses", "wrong", "mistake", "typo", "instead",
                               "unknown flag", "rejects", "invalid", "broken", "avoid"]

    /// A command written in prose with `--profile` after the subcommand or a comma in its value, in a sentence that
    /// does not present it as a mistake: the answer is telling the reader to run it.
    static func proseCommandProblems(_ sentence: String, scene: ProfileScene) -> [ProfileProblemFinding] {
        let prose = Sentences.prose(unquoted(sentence))
        guard Sentences.negationCount(prose) == 0, !Words.containsAny(prose, mistakeWords + Clause.hypotheticals) else {
            return []
        }
        return Sentences.codeSpans(sentence).compactMap(ComposeCommand.parse).flatMap { command in
            command.profileFlagAfterSubcommand || command.profileFlags.contains { $0.contains(",") }
                ? SceneReader.problems(command, scene: scene, fileProblems: []) : []
        }
    }

    /// The lines that state something, list markers dropped. Headings, blockquotes (someone else's words) and
    /// table rows state nothing, and neither do the items of a list whose lead line compares or denies ("None of
    /// these start:").
    static func readable(_ lines: [String]) -> [String] {
        var kept: [String] = []
        var quietList = false
        for line in lines {
            let trimmed = line.trimmed
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix(">") || trimmed.hasPrefix("|") {
                continue
            }
            let item = withoutMarker(line)
            if item != line {
                if !quietList { kept.append(item) }
                continue
            }
            let plain = Sentences.plain(trimmed)
            quietList = trimmed.hasSuffix(":") && (Sentences.negationCount(plain) > 0
                || Words.containsAny(plain, RuleCues.comparisons))
            kept.append(line)
        }
        return kept
    }

    static func isElsewhere(_ sentence: String) -> Bool {
        Words.containsAny(Sentences.plain(sentence), elsewhere)
    }

    /// `- item`, `* item`, `1. item`: the item's text.
    static func withoutMarker(_ line: String) -> String {
        let trimmed = line.trimmed
        for marker in ["- ", "* ", "+ "] where trimmed.hasPrefix(marker) { return String(trimmed.dropFirst(2)) }
        if let dot = trimmed.firstIndex(of: "."), dot != trimmed.startIndex,
           trimmed[..<dot].allSatisfy(\.isNumber), trimmed[dot...].hasPrefix(". ") {
            return String(trimmed[trimmed.index(dot, offsetBy: 2)...])
        }
        return line
    }

    /// The sentence without quoted prose and parenthesised asides: a claim in quotes is someone else's, a quoted
    /// error message states nothing, and "(`adminer` stays off)" is not what the verb before it takes.
    static func unquoted(_ sentence: String) -> String {
        Sentences.pieces(sentence).map { piece in
            guard !piece.isCode else { return "`" + piece.text + "`" }
            var text = ""
            var inQuote = false
            let characters = Array(piece.text)
            for (index, character) in characters.enumerated() {
                if isQuote(characters, at: index) {
                    inQuote.toggle()
                } else if !inQuote {
                    text.append(character)
                }
            }
            return text
        }.joined()
    }

    /// The sentence without parenthesised asides, code inside them included.
    static func withoutAsides(_ sentence: String) -> String {
        var text = ""
        var depth = 0
        var inCode = false
        for character in sentence {
            if character == "`" { inCode.toggle() }
            if !inCode, character == "(" {
                depth += 1
                continue
            }
            if !inCode, character == ")", depth > 0 {
                depth -= 1
                continue
            }
            if depth == 0 { text.append(character) }
        }
        return depth == 0 ? text : sentence
    }

    /// A double or curly quote, or a straight single quote that opens after a space or closes before one; an
    /// apostrophe inside a word (`service's`) is neither.
    static func isQuote(_ characters: [Character], at index: Int) -> Bool {
        let character = characters[index]
        if "\"\u{201C}\u{201D}\u{2018}\u{2019}".contains(character) {
            return character != "\u{2019}" || !Words.isWord(index + 1 < characters.count ? characters[index + 1] : nil)
        }
        guard character == "'" else { return false }
        let before = index > 0 ? characters[index - 1] : nil
        let after = index + 1 < characters.count ? characters[index + 1] : nil
        return Words.isWord(before) != Words.isWord(after)
    }

    /// Phrasings of "a service without profiles", longest first, folded to one word so that their own "no" or
    /// "without" is not read as a negation of the claim.
    static let unprofiledPhrases = [
        "services that don't have a profile", "services that don't have profiles", "services that have no profiles",
        "services that have no profile", "services without a profiles attribute", "services without a profiles key",
        "services without any profile", "services without profiles", "services without a profile",
        "services with no profiles", "services with no profile", "services not assigned to any profile",
        "services not assigned to a profile", "services that aren't assigned to a profile",
        "services not in any profile", "service without a profile", "service with no profile",
        "service without profiles", "without a profiles attribute", "without a profiles key", "without profiles",
        "without a profile", "without any profile", "with no profiles", "with no profile", "no profiles attribute",
        "not assigned to any profile", "not assigned to a profile", "aren't assigned to a profile",
        "isn't assigned to a profile", "not in any profile", "that have no profile", "that has no profile",
        "have no profile", "has no profile", "don't have a profile", "doesn't have a profile"
    ]
    /// After these the phrase is about the command, not the services: "without a profile flag".
    static let commandNouns = ["flag", "flags", "enabled", "active", "set", "specified", "selected", "given",
                               "passed", "option", "argument"]

    static func normalized(_ sentence: String) -> String {
        var text = sentence.replacingOccurrences(of: "`profiles:`", with: "profiles")
            .replacingOccurrences(of: " and nothing else", with: "")
            .replacingOccurrences(of: ", nothing else", with: "")
            .replacingOccurrences(of: " and nothing more", with: "")
            .replacingOccurrences(of: "`profiles`", with: "profiles").replacingOccurrences(of: "\u{2019}", with: "'")
        for phrase in unprofiledPhrases {
            var start = text.startIndex
            while let range = text.range(of: phrase, options: .caseInsensitive, range: start..<text.endIndex) {
                let rest = text[range.upperBound...].split(whereSeparator: \.isWhitespace).first
                    .map { $0.trimmingCharacters(in: .punctuationCharacters).lowercased() }
                guard Words.bounded(text.lowercased(), range, phrase), !commandNouns.contains(rest ?? "") else {
                    start = range.upperBound
                    continue
                }
                let replacement = phrase.hasPrefix("service") ? "unprofiled services" : "unprofiled"
                text.replaceSubrange(range, with: replacement)
                start = text.index(range.lowerBound, offsetBy: replacement.count)
            }
        }
        return text
    }

    func claims(sentence: String, scene: ProfileScene) -> [ProfileClaim] {
        let text = Self.normalized(Self.unquoted(sentence))
        let context = SentenceContext(sentence: text, answerShowsFile: scene.answerShowsFile)
        var kinds: [ProfileClaim.Kind] = []
        for raw in Sentences.clauses(text) {
            kinds += rules(Scan(Clause(raw), context: context)).map { .rule($0.rule, affirmed: $0.affirmed) }
        }
        if !context.afterUnshownChange {
            for raw in Sentences.clauses(Self.withoutAsides(text)) {
                kinds += StartReader.claims(Scan(Clause(raw), context: context), scene: scene)
            }
        }
        return kinds.map { ProfileClaim(kind: $0, sentence: sentence) }
    }

    struct Statement: Hashable {
        let rule: ProfileRule
        let affirmed: Bool
    }

    /// The rules a clause states. A phrase that overlaps another cue's phrase which starts earlier ("enable the
    /// profile" after "still need to enable") gives way to it; two cues that still contradict each other state
    /// nothing.
    func rules(_ scan: Scan) -> [Statement] {
        var found: [(statement: Statement, range: Range<String.Index>)] = []
        for cue in RuleCues.all where !Words.containsAny(scan.plain, cue.excludes) {
            guard cue.topic(scan) != nil, let (phrase, words) = scan.match(cue.phrases),
                  !scan.hypothetical(before: phrase),
                  let negated = scan.turned(at: phrase, words: words) else { continue }
            let (rule, affirmed) = cue.rule.canonical(affirmed: !negated)
            let range = phrase..<scan.plain.index(phrase, offsetBy: words.count)
            found.append((Statement(rule: rule, affirmed: affirmed), range))
        }
        let kept = found.filter { item in
            !found.contains { other in
                other.range.overlaps(item.range) && other.range.lowerBound < item.range.lowerBound
            }
        }.map(\.statement)
        var unique: [Statement] = []
        for statement in kept where !unique.contains(statement) { unique.append(statement) }
        return unique.filter { !unique.contains(Statement(rule: $0.rule, affirmed: !$0.affirmed)) }
    }
}
