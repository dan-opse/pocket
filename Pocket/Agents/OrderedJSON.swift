import Foundation

/// JSON that remembers the order of its keys and the exact spelling of every value.
/// Apple's JSON tools shuffle keys, which would scramble someone's settings file.
enum OrderedJSON: Equatable {
    struct Member: Equatable {
        /// Still in quotes, exactly as written in the file.
        var rawKey: String
        var value: OrderedJSON
    }

    case object([Member])
    case array([OrderedJSON])
    /// Text, a number, true, false or null, exactly as written in the file.
    case raw(String)

    static func string(_ text: String) -> OrderedJSON { .raw(quoted(text)) }
    static func number(_ number: Int) -> OrderedJSON { .raw(String(number)) }
    static func object(_ pairs: KeyValuePairs<String, OrderedJSON>) -> OrderedJSON {
        .object(pairs.map { Member(rawKey: quoted($0.key), value: $0.value) })
    }

    var items: [OrderedJSON]? {
        if case .array(let items) = self { items } else { nil }
    }

    var members: [Member]? {
        if case .object(let members) = self { members } else { nil }
    }

    var text: String? {
        if case .raw(let raw) = self { Self.unquoted(raw) } else { nil }
    }

    /// Reads or changes one key of an object. A new key goes last, and nil removes the key.
    subscript(key: String) -> OrderedJSON? {
        get { members?.first { Self.unquoted($0.rawKey) == key }?.value }
        set {
            guard var members else { return }
            let index = members.firstIndex { Self.unquoted($0.rawKey) == key }
            switch (index, newValue) {
            case (let index?, let value?): members[index].value = value
            case (let index?, nil): members.remove(at: index)
            case (nil, let value?): members.append(Member(rawKey: Self.quoted(key), value: value))
            case (nil, nil): break
            }
            self = .object(members)
        }
    }

    /// Whether both say the same, whatever the order of their keys and the spelling of their text.
    func means(_ other: OrderedJSON) -> Bool {
        switch (self, other) {
        case (.object(let mine), .object(let theirs)):
            mine.count == theirs.count && mine.allSatisfy { member in
                Self.unquoted(member.rawKey).flatMap { other[$0] }.map(member.value.means) ?? false
            }
        case (.array(let mine), .array(let theirs)):
            mine.count == theirs.count && zip(mine, theirs).allSatisfy { $0.means($1) }
        case (.raw, .raw):
            self == other || (text != nil && text == other.text)
        default:
            false
        }
    }

    private static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        // Encoding plain text can't fail.
        return String(decoding: try! encoder.encode(text), as: UTF8.self)
    }

    private static func unquoted(_ raw: String) -> String? {
        try? JSONDecoder().decode(String.self, from: Data(raw.utf8))
    }
}

// MARK: - Writing

extension OrderedJSON {
    /// Laid out with two-space indents, the way the agents write their own files.
    func formatted(indent: String = "") -> String {
        let inner = indent + "  "
        switch self {
        case .raw(let raw):
            return raw
        case .array(let items):
            return Self.block("[", items.map { $0.formatted(indent: inner) }, "]", indent: indent)
        case .object(let members):
            let lines = members.map { "\($0.rawKey): \($0.value.formatted(indent: inner))" }
            return Self.block("{", lines, "}", indent: indent)
        }
    }

    private static func block(_ open: String, _ lines: [String], _ close: String, indent: String) -> String {
        guard !lines.isEmpty else { return open + close }
        let body = lines.map { "\(indent)  \($0)" }.joined(separator: ",\n")
        return "\(open)\n\(body)\n\(indent)\(close)"
    }
}
