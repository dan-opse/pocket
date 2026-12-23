import SwiftUI

/// Shows an agent's Markdown with its headings, lists, code and tables, sized for the notch.
struct MarkdownView: View {
    private let blocks: [Markdown.Block]

    /// Nil if it can't be shown well. Very long text would make the notch stutter, and text that
    /// is only definitions would show as nothing.
    init?(_ source: String) {
        guard source.utf8.count <= 20_000 else { return nil }
        blocks = Markdown(source).blocks
        if blocks.isEmpty { return nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks) { block in
                view(for: block)
                    // Always as tall as its text, so nothing is cut short.
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(for block: Markdown.Block) -> some View {
        switch block.kind {
        case .paragraph:
            Text(block.text)
        case .heading(let level):
            Text(block.text)
                .font(.system(size: level == 1 ? 15 : level == 2 ? 14 : 12, weight: .semibold))
                .padding(.top, 2)
                .accessibilityAddTraits(.isHeader)
        case .listItem(let marker, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker)
                    .foregroundStyle(.white.opacity(0.5))
                    .monospacedDigit()
                    .frame(minWidth: 12, alignment: .trailing)
                Text(block.text)
            }
            .padding(.leading, CGFloat(depth) * 16)
        case .code:
            Text(String(block.text.characters).trimmingCharacters(in: .newlines))
                .font(.system(size: 11, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 8))
        case .quote:
            Text(block.text)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Capsule().fill(.white.opacity(0.25)).frame(width: 2) }
        case .line:
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
        case .table(let rows):
            table(rows)
        }
    }

    private func table(_ rows: [[AttributedString]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(rows.indices, id: \.self) { row in
                if row > 0 { Rectangle().fill(.white.opacity(0.12)).frame(height: 1).gridCellUnsizedAxes(.horizontal) }
                GridRow {
                    ForEach(rows[row].indices, id: \.self) { column in
                        Text(rows[row][column])
                            .fontWeight(row == 0 ? .semibold : nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .font(.system(size: 11))
        .padding(8)
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 8))
    }
}
