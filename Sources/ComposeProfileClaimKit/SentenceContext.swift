/// What a whole sentence says that a clause of it may lean on.
struct SentenceContext: Sendable {
    /// The sentence speaks of the file after a change the conversation does not show ("If you move `db` into
    /// `debug`, ...", "Now `docker compose --profile debug up` starts both"): what a command starts there cannot be
    /// read from the file shown.
    var afterUnshownChange = false

    static let changeVerbs = ["add", "move", "put", "change", "give", "assign", "remove", "drop", "rename", "edit",
                              "update", "fix", "mark", "list", "declare", "make"]
    static let afterMarkers = ["now", "then", "after that", "afterwards", "with this change", "with that change",
                               "with that in place", "once that's done", "after the change", "after the fix",
                               "with the fix", "with this fix", "from then on", "after this"]

    init(sentence: String = "", answerShowsFile: Bool = true) {
        let plain = Sentences.plain(sentence)
        let words = plain.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
        var conditional = false
        for (index, word) in words.enumerated() where ["if", "once", "after", "when"].contains(word)
            && index + 2 < words.count && words[index + 1] == "you" {
            conditional = conditional || Self.changeVerbs.contains(words[index + 2])
        }
        let after = Self.afterMarkers.contains { plain.hasPrefix($0 + " ") || plain.hasPrefix($0 + ",") }
        afterUnshownChange = conditional || after && !answerShowsFile
    }
}
