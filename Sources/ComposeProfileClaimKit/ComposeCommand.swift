/// A `docker compose` command, as far as profiles are concerned.
public struct ComposeCommand: Sendable, Hashable {
    /// The command as written.
    public let text: String
    /// `up`, `run`, `down`...; empty when there is none.
    public let subcommand: String
    /// The `--profile` values, in order, each as written: `--profile a,b` is one name, `a,b`.
    public let profileFlags: [String]
    /// `COMPOSE_PROFILES=...` written in front of the command.
    public let inlineProfiles: String?
    /// The services named after the subcommand (for `run`, the one service).
    public let targets: [String]
    /// `--profile` after the subcommand: compose stops with "unknown flag: --profile".
    public let profileFlagAfterSubcommand: Bool
    /// `--no-deps`: the targets start without their dependencies, which must still be enabled.
    public let noDeps: Bool
    /// More than one `-f`, or `--project-directory`: the command may read another file than the one shown.
    public let readsOtherFiles: Bool
    /// `--env-file`: `COMPOSE_PROFILES` may come from a file the conversation does not show.
    public let readsOtherEnvFile: Bool

    /// Global options of `docker compose` that take a value.
    static let globalValues: Set<String> = ["-f", "--file", "-p", "--project-name", "--env-file", "--project-directory",
                                            "--ansi", "--progress", "--parallel", "--profile"]
    /// Options of `up` and `run` that take a value.
    static let commandValues: Set<String> = ["--scale", "-t", "--timeout", "--exit-code-from", "--attach",
                                             "--no-attach", "--pull", "--wait-timeout", "-e", "--env", "--name",
                                             "-u", "--user", "-w", "--workdir", "-v", "--volume", "-p", "--publish",
                                             "--entrypoint", "-l", "--label", "--cap-add", "--cap-drop",
                                             "--env-from-file"]

    /// Reads a command line; `nil` when it does not run `docker compose` (or `docker-compose`).
    public static func parse(_ line: String) -> ComposeCommand? {
        var tokens = tokenize(line)
        var inline: String?
        while let first = tokens.first, first == "sudo" || first == "env" || isAssignment(first) {
            if first.hasPrefix("COMPOSE_PROFILES=") { inline = String(first.dropFirst(17)) }
            tokens.removeFirst()
        }
        if tokens.first == "docker-compose" {
            tokens.removeFirst()
        } else if tokens.count >= 2, tokens[0] == "docker", tokens[1] == "compose" {
            tokens.removeFirst(2)
        } else {
            return nil
        }
        var reader = Reader(tokens: tokens)
        reader.readGlobals()
        reader.readCommand()
        return ComposeCommand(text: line.trimmed, subcommand: reader.subcommand, profileFlags: reader.profiles,
                              inlineProfiles: inline, targets: reader.targets,
                              profileFlagAfterSubcommand: reader.lateProfile, noDeps: reader.noDeps,
                              readsOtherFiles: reader.files > 1 || reader.projectDirectory,
                              readsOtherEnvFile: reader.envFile)
    }

    struct Reader {
        var tokens: [String]
        var index = 0
        var subcommand = ""
        var profiles: [String] = []
        var targets: [String] = []
        var files = 0
        var projectDirectory = false
        var envFile = false
        var lateProfile = false
        var noDeps = false

        /// The value of an option written `--name value` or `--name=value`.
        mutating func value(of token: String) -> (name: String, value: String?) {
            if let equals = token.firstIndex(of: "="), token.hasPrefix("--") {
                return (String(token[..<equals]), String(token[token.index(after: equals)...]))
            }
            index += 1
            return (token, index < tokens.count ? tokens[index] : nil)
        }

        mutating func readGlobals() {
            while index < tokens.count {
                let token = tokens[index]
                guard token.hasPrefix("-") else {
                    subcommand = token
                    index += 1
                    return
                }
                let name = token.prefix { $0 != "=" }
                if globalValues.contains(String(name)) {
                    let (option, value) = value(of: token)
                    switch option {
                    case "--profile": if let value { profiles.append(value) }
                    case "-f", "--file": files += 1
                    case "--env-file": envFile = true
                    case "--project-directory": projectDirectory = true
                    default: break
                    }
                }
                index += 1
            }
        }

        mutating func readCommand() {
            while index < tokens.count {
                let token = tokens[index]
                index += 1
                if token.hasPrefix("-") {
                    let name = String(token.prefix { $0 != "=" })
                    if name == "--profile" { lateProfile = true }
                    if name == "--no-deps" { noDeps = true }
                    if commandValues.contains(name), !token.contains("=") { index += 1 }
                    continue
                }
                targets.append(token)
                // `run` takes one service; the rest is the command it runs.
                if subcommand == "run" { return }
            }
        }
    }

    static func isAssignment(_ token: String) -> Bool {
        guard let equals = token.firstIndex(of: "=") else { return false }
        return Names.isName(String(token[..<equals]))
    }

    /// The words of a command line, quotes removed; a shell prompt, comments and anything after `&&`, `||`, `;` or
    /// `|` are dropped.
    static func tokenize(_ line: String) -> [String] {
        var text = line.trimmed
        if text.hasPrefix("$ ") { text.removeFirst(2) }
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var started = false
        for character in text {
            if let open = quote {
                if character == open { quote = nil } else { current.append(character) }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                started = true
            } else if character.isWhitespace {
                if started || !current.isEmpty { tokens.append(current) }
                current = ""
                started = false
            } else {
                current.append(character)
            }
        }
        if started || !current.isEmpty { tokens.append(current) }
        if let end = tokens.firstIndex(where: { ["&&", "||", ";", "|", "#", "\\"].contains($0) }) {
            tokens = Array(tokens[..<end])
        }
        return tokens
    }
}
