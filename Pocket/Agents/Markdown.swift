import Foundation

/// Text in Markdown, split into the pieces a page is made of. Apple's own reader does the parsing.
nonisolated struct Markdown: Equatable {
    enum Kind: Equatable {
        case paragraph
        /// 1 is the biggest.
        case heading(Int)
        /// What to put in front: a bullet, a number, or nothing for a later paragraph of the same item.
        case listItem(marker: String, depth: Int)
        case code
        case quote
        case line
        /// Rows of cells, with the headings first.
        case table([[AttributedString]])
    }

    struct Block: Equatable, Identifiable {
        let id: Int
        var kind: Kind
        var text = AttributedString()
    }

    private(set) var blocks: [Block] = []

    init(_ source: String) {
        guard let parsed = try? AttributedString(
            markdown: source, options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        ) else {
            blocks = [Block(id: 0, kind: .paragraph, text: AttributedString(source))]
            return
        }
        var startedItems: Set<Int> = []
        for (intent, range) in parsed.runs[\.presentationIntent] {
            let parts = intent?.components ?? [] // From the inside out.
            let text = Self.withSafeLinks(AttributedString(parsed[range]))
            if parts.contains(where: \.isTable) {
                addCell(text, parts)
            } else {
                add(Self.kind(of: parts, startedItems: &startedItems), text)
            }
        }
    }

    private mutating func add(_ kind: Kind, _ text: AttributedString) {
        blocks.append(Block(id: blocks.count, kind: kind, text: text))
    }

    private static func kind(of parts: [PresentationIntent.IntentType], startedItems: inout Set<Int>) -> Kind {
        for part in parts {
            switch part.kind {
            case .header(let level): return .heading(level)
            case .codeBlock: return .code
            case .thematicBreak: return .line
            default: continue
            }
        }
        // The innermost item is the one this text belongs to, and the list right after it says which marker it has.
        if let index = parts.firstIndex(where: { $0.ordinal != nil }), let ordinal = parts[index].ordinal {
            let isNew = startedItems.insert(parts[index].identity).inserted
            let isNumbered = parts.dropFirst(index + 1).first?.kind == .orderedList
            let depth = parts.count { $0.ordinal != nil } - 1
            return .listItem(marker: isNew ? (isNumbered ? "\(ordinal)." : "•") : "", depth: depth)
        }
        return parts.contains { $0.kind == .blockQuote } ? .quote : .paragraph
    }

    /// Cells arrive one by one, and empty ones not at all, so each goes to the place it names.
    private mutating func addCell(_ text: AttributedString, _ parts: [PresentationIntent.IntentType]) {
        var column = 0, row = 0, columns = 0, table = 0
        for part in parts {
            switch part.kind {
            case .tableCell(let index): column = index
            case .tableRow(let index): row = index
            case .table(let all): (columns, table) = (all.count, part.identity)
            default: break
            }
        }
        // Rows are numbered from 1, as the headings are row 0.
        let blockID = -table - 1
        var rows: [[AttributedString]] = []
        if let last = blocks.last, last.id == blockID, case .table(let started) = last.kind {
            rows = started
            blocks.removeLast()
        }
        while rows.count <= row { rows.append(Array(repeating: AttributedString(), count: columns)) }
        if column < columns { rows[row][column] = text }
        blocks.append(Block(id: blockID, kind: .table(rows)))
    }

    /// An agent's text can link to anything. Only web pages can be opened from the notch.
    private static func withSafeLinks(_ text: AttributedString) -> AttributedString {
        var text = text
        for (link, range) in text.runs[\.link] where link != nil && !["http", "https"].contains(link?.scheme?.lowercased()) {
            text[range].link = nil
        }
        return text
    }
}

private nonisolated extension PresentationIntent.IntentType {
    var isTable: Bool { if case .table = kind { true } else { false } }
    /// Which item of its list this is, if it is one.
    var ordinal: Int? { if case .listItem(let ordinal) = kind { ordinal } else { nil } }
}
