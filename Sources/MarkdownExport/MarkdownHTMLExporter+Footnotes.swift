import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    /// Renders a `[^label]: …` definition and its multi-paragraph
    /// continuations (following lines indented ≥4 columns, and the blank lines
    /// between them), appending the result to `footnotes`. Returns the index just
    /// past the consumed lines so the main loop continues after them. Consuming
    /// the continuations here keeps them from also rendering as standalone
    /// indented-code blocks. A repeated label is dropped (no duplicate anchors).
    func consumeFootnoteDefinition(block: MarkdownBlock, blocks: [MarkdownBlock], from index: Int) -> Int {
        var contEnd = index + 1
        var continuationLines: [String] = []
        while contEnd < blocks.count {
            if case .blank = blocks[contEnd].kind {
                continuationLines.append("")
                contEnd += 1
                continue
            }
            guard MarkdownHTMLExporter.leadingWhitespace(of: blocks[contEnd].sourceRange, in: nsSource) >= 4 else { break }
            let line = safeSubstring(blocks[contEnd].sourceRange)
            continuationLines.append(String(line.drop { $0 == " " || $0 == "\t" }))
            contEnd += 1
        }
        while continuationLines.last == "" { continuationLines.removeLast() }

        if let label = extractFootnoteLabel(block: block),
           !footnotes.contains(where: { $0.label == label }) {
            let html: String
            if continuationLines.contains(where: { !$0.isEmpty }) {
                // Multi-paragraph: render first line + continuations as block markdown.
                // Drop the space separating the `[^label]:` marker from its
                // content so it doesn't leak into the first rendered paragraph.
                let firstLine = String(safeSubstring(block.contentRange).drop { $0 == " " || $0 == "\t" })
                let fullSource = ([firstLine] + continuationLines).joined(separator: "\n")
                html = MarkdownHTMLExporter.htmlBody(from: fullSource, syntaxOptions: syntaxOptions, nestingDepth: nestingDepth + 1)
            } else {
                html = renderInline(in: block.contentRange).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            footnotes.append((label: label, html: html))
        }
        return contEnd
    }

    /// Footnote definitions in first-reference order — the near-universal
    /// convention — rather than definition order. `spans` is sorted by document
    /// position, so each label's first occurrence gives the citation order. A
    /// reference with no definition falls out of the lookup, and a definition
    /// never referenced never appears, so the section stays free of orphans.
    func orderedUsedFootnotes() -> [(label: String, html: String)] {
        var order: [String] = []
        var seen: Set<String> = []
        for span in spans {
            guard case let .footnoteReference(label) = span.kind, seen.insert(label).inserted else { continue }
            order.append(label)
        }
        let byLabel = Dictionary(footnotes.map { ($0.label, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { byLabel[$0] }
    }
}
