import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    enum FootnoteBody {
        case inline(NSRange)
        case blocks(String)
    }

    /// Collect a definition and its indented continuations. Render its body
    /// later, so citations in an unused definition do not create backlinks.
    func consumeFootnoteDefinition(block: MarkdownBlock, blocks: [MarkdownBlock], from index: Int) -> Int {
        var contEnd = index + 1
        var continuationLines: [String] = []
        while contEnd < blocks.count {
            if case .blank = blocks[contEnd].kind {
                continuationLines.append("")
                contEnd += 1
                continue
            }
            let line = safeSubstring(blocks[contEnd].sourceRange)
            guard let body = MarkdownParser.footnoteContinuationBody(in: line) else { break }
            continuationLines.append(String(body))
            contEnd += 1
        }
        while continuationLines.last == "" { continuationLines.removeLast() }

        if let label = extractFootnoteLabel(block: block), footnoteBodies[label] == nil {
            if continuationLines.contains(where: { !$0.isEmpty }) {
                let firstLine = String(safeSubstring(block.contentRange).drop { $0 == " " || $0 == "\t" })
                footnoteBodies[label] = .blocks(([firstLine] + continuationLines).joined(separator: "\n"))
            } else {
                footnoteBodies[label] = .inline(block.contentRange)
            }
        }
        return contEnd
    }

    func renderFootnotes() -> String? {
        guard !footnoteScope.citedLabels.isEmpty else { return nil }

        // A used definition can cite another note. Grow the queue as its body
        // renders, then assemble the backlinks once every citation is known.
        var rendered: [(label: String, note: MarkdownHTMLFootnoteScope.Note, html: String)] = []
        var index = 0
        while index < footnoteScope.citedLabels.count {
            let label = footnoteScope.citedLabels[index]
            index += 1
            guard let body = footnoteBodies[label], let note = footnoteScope.noteDefinedHere(label) else { continue }
            let html: String
            switch body {
            case .inline(let range):
                html = renderInline(in: range).trimmingCharacters(in: .whitespacesAndNewlines)
            case .blocks(let source):
                html = renderNestedBlocks(source)
            }
            rendered.append((label, note, html))
        }

        guard !rendered.isEmpty else { return nil }
        var section = "<section class=\"footnotes\"><ol>"
        let firstNote = switch footnoteBodies[rendered[0].label] {
        case .inline(let range)?: safeSubstring(range)
        case .blocks(let source)?: source
        case nil: ""
        }
        for (label, note, html) in rendered {
            let links = note.references.enumerated().map { index, reference in
                let number = index + 1
                let arrow = "\u{21A9}"
                let description = escapeAttribute("Back to reference \(number) for footnote \(label)")
                let title = note.references.count > 1 ? "\(arrow)\(number)" : arrow
                return "<a href=\"#\(escapeAttribute(reference))\" class=\"footnote-backref\""
                    + " aria-label=\"\(description)\">\(title)</a>"
            }.joined(separator: " ")
            section += "<li id=\"\(escapeAttribute(note.anchor))\">\(html) \(links)</li>"
        }
        return addingDirection(to: section + "</ol></section>", text: firstNote)
    }
}
