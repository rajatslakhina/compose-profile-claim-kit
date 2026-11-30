/// A YAML value as far as a compose file needs one: scalars stay text, the way compose reads them.
indirect enum ComposeNode: Sendable, Hashable {
    case null
    case scalar(String)
    case list([ComposeNode])
    case map([ComposeEntry])

    /// The value under a key of a mapping; the last one when a key repeats.
    subscript(key: String) -> ComposeNode? {
        entry(key)?.value
    }

    /// The entry for a key of a mapping; the last one when a key repeats.
    func entry(_ key: String) -> ComposeEntry? {
        entries?.last { $0.key == key }
    }

    var text: String? {
        if case let .scalar(text) = self { return text }
        return nil
    }

    var items: [ComposeNode]? {
        if case let .list(items) = self { return items }
        return nil
    }

    var entries: [ComposeEntry]? {
        if case let .map(entries) = self { return entries }
        return nil
    }
}

struct ComposeEntry: Sendable, Hashable {
    let key: String
    let value: ComposeNode
    /// The line of the file the key is on.
    let line: Int
}
