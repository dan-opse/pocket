import Foundation

extension OrderedJSON {
    /// Fails if the data isn't strictly valid JSON, or if an object has the same key twice:
    /// it isn't clear which one counts, so a change could end up in the wrong one.
    init?(_ data: Data) {
        // Apple's reader does the strict checking, so the parser below can stay simple.
        guard (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil else { return nil }
        var parser = OrderedJSONParser(bytes: Array(data))
        guard let value = parser.parseDocument() else { return nil }
        self = value
    }
}

/// Splits JSON that is already known to be valid into its parts, keeping order and spelling.
/// Still returns nil instead of crashing if it meets something it doesn't expect.
private struct OrderedJSONParser {
    let bytes: [UInt8]
    var position = 0

    mutating func parseDocument() -> OrderedJSON? {
        guard let value = parseValue() else { return nil }
        skipSpaces()
        return position == bytes.count ? value : nil
    }

    private mutating func parseValue() -> OrderedJSON? {
        skipSpaces()
        switch peek {
        case UInt8(ascii: "{"): return parseObject()
        case UInt8(ascii: "["): return parseArray()
        case UInt8(ascii: "\""): return parseString().map(OrderedJSON.raw)
        default: return parseWord().map(OrderedJSON.raw)
        }
    }

    private mutating func parseObject() -> OrderedJSON? {
        var members: [OrderedJSON.Member] = []
        var names: Set<String> = []
        position += 1
        if take("}") { return .object([]) }
        repeat {
            skipSpaces()
            guard let key = parseString(), let name = OrderedJSON.raw(key).text, names.insert(name).inserted, take(":"), let value = parseValue() else { return nil }
            members.append(.init(rawKey: key, value: value))
        } while take(",")
        return take("}") ? .object(members) : nil
    }

    private mutating func parseArray() -> OrderedJSON? {
        var items: [OrderedJSON] = []
        position += 1
        if take("]") { return .array([]) }
        repeat {
            guard let value = parseValue() else { return nil }
            items.append(value)
        } while take(",")
        return take("]") ? .array(items) : nil
    }

    /// Returns the text with its quotes and escapes untouched.
    private mutating func parseString() -> String? {
        guard peek == UInt8(ascii: "\"") else { return nil }
        let start = position
        position += 1
        while let byte = peek, byte != UInt8(ascii: "\"") {
            // A backslash protects the next character, which may be a quote.
            position += byte == UInt8(ascii: "\\") ? 2 : 1
        }
        guard peek != nil else { return nil }
        position += 1
        return String(decoding: bytes[start..<position], as: UTF8.self)
    }

    /// A number, true, false or null: everything up to the next space or punctuation.
    private mutating func parseWord() -> String? {
        let start = position
        while let byte = peek, !" \t\r\n,]}".utf8.contains(byte) { position += 1 }
        return start == position ? nil : String(decoding: bytes[start..<position], as: UTF8.self)
    }

    private var peek: UInt8? { position < bytes.count ? bytes[position] : nil }

    private mutating func skipSpaces() {
        while let byte = peek, " \t\r\n".utf8.contains(byte) { position += 1 }
    }

    /// Steps over the given punctuation if it comes next.
    private mutating func take(_ character: Unicode.Scalar) -> Bool {
        skipSpaces()
        guard peek == UInt8(ascii: character) else { return false }
        position += 1
        return true
    }
}
