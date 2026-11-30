import Foundation

/// A clause ready for matching: its words folded with code marks removed, and where each code span sits in them.
/// A phrase found inside a code span does not count (`down` in `docker compose down`); one that starts in prose may run
/// into code (`removes the volume` over `` the `pgdata` volume ``).
struct Scan {
    let clause: Clause
    let plain: String
    let codes: [(code: String, range: Range<String.Index>)]
    /// What the whole sentence says, for a clause that leans on another one ("`down -v` stops the containers but
    /// keeps the volumes").
    let context: SentenceContext

    init(_ clause: Clause, context: SentenceContext) {
        self.clause = clause
        self.context = context
        var plain = ""
        var codes: [(String, Range<String.Index>)] = []
        var offsets: [(code: String, span: Range<Int>)] = []
        for piece in Sentences.pieces(clause.text) {
            let folded = piece.text.folded
            if piece.isCode { offsets.append((piece.text, plain.count..<plain.count + folded.count)) }
            plain += folded
        }
        for (code, span) in offsets {
            let start = plain.index(plain.startIndex, offsetBy: span.lowerBound)
            codes.append((code, start..<plain.index(start, offsetBy: span.count)))
        }
        self.plain = plain
        self.codes = codes
    }

    func inCode(_ index: String.Index) -> Bool {
        codes.contains { $0.range.contains(index) }
    }

    /// The first place a phrase occurs as words, starting in prose, at or after `from`.
    func position(of phrase: String, from: String.Index? = nil) -> String.Index? {
        var start = from ?? plain.startIndex
        while start < plain.endIndex, let range = plain.range(of: phrase, range: start..<plain.endIndex) {
            if Words.bounded(plain, range, phrase), !inCode(range.lowerBound) { return range.lowerBound }
            start = plain.index(after: range.lowerBound)
        }
        return nil
    }

    /// The first place a phrase occurs as words, code included: for topics such as "the `external` volume".
    func anyPosition(of phrases: [String]) -> String.Index? {
        phrases.compactMap { Words.position(plain, $0) }.min()
    }

    func first(of phrases: [String], from: String.Index? = nil) -> String.Index? {
        match(phrases, from: from)?.position
    }

    /// The earliest phrase found, and where.
    func match(_ phrases: [String], from: String.Index? = nil) -> (position: String.Index, phrase: String)? {
        phrases.compactMap { phrase in position(of: phrase, from: from).map { ($0, phrase) } }
            .min { $0.0 < $1.0 }
    }

    func contains(_ phrases: [String]) -> Bool {
        first(of: phrases) != nil
    }

    /// A negation just before `index`: "does not delete", "don't need to declare", "is not a bind mount".
    func negated(before index: String.Index) -> Bool {
        var words = plain[..<index].split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
        if let last = words.last, ["actually", "really", "always", "ever", "even", "necessarily", "just", "a", "an",
                                   "the"].contains(last) {
            words.removeLast()
        }
        guard let last = words.last else { return false }
        return ["not", "never", "cannot"].contains(last) || last.hasSuffix("n't")
    }

    /// Whether a phrase found at `index` is turned round: a negation just before it or inside it ("doesn't keep",
    /// "don't need to declare") turns it; `nil` when the clause holds any other negation, which leaves it unsaid.
    func turned(at index: String.Index, words: String) -> Bool? {
        let before = negated(before: index)
        let inside = Sentences.negationCount(words)
        guard negations == (before ? 1 : 0) + inside else { return nil }
        return before != (inside % 2 == 1)
    }

    /// How many negations the clause's prose holds.
    var negations: Int {
        Sentences.negationCount(clause.prose)
    }

    /// A word of expectation or supposition before `index`.
    func hypothetical(before index: String.Index) -> Bool {
        Words.containsAny(String(plain[..<index]), Clause.hypotheticals)
    }
}
