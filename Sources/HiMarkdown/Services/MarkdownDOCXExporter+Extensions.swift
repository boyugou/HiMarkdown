import Foundation

extension MarkdownDOCXExporter.DocumentBuilder {
    // MARK: - Alerts

    /// Renders an alert callout (`> [!NOTE]`) as a quote-styled block led by
    /// a bold label run (`Note`, `Tip`, …), so the callout's kind survives even
    /// though Word has no native alert construct.
    func alertParagraphs(_ block: MarkdownBlock, kind: MarkdownBlock.AlertKind) -> String {
        let raw = substring(block.contentRange)
        let body = raw
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { stripQuoteMarker(String($0)) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var labelStyle = RunStyle()
        labelStyle.bold = true
        let label = kind.rawValue.prefix(1).uppercased() + kind.rawValue.dropFirst()
        // The label stands at the side where the text of the callout starts.
        let direction = MarkdownWritingDirection.startsAtRight(body) ? "<w:bidi/>" : ""
        var output = "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/>\(direction)</w:pPr>"
            + "\(MarkdownDOCXExporter.run(label, style: labelStyle))</w:p>"
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let runs = renderInlineString(String(line), style: RunStyle(), depth: 0)
            output += "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/></w:pPr>\(runs)</w:p>"
        }
        return output
    }

    // MARK: - Definition lists

    func definitionTermParagraph(_ block: MarkdownBlock) -> String {
        var style = RunStyle()
        style.bold = true
        let runs = renderInlineRuns(in: block.contentRange, style: style)
        return "<w:p><w:pPr><w:spacing w:after=\"0\"/></w:pPr>\(runs)</w:p>"
    }

    func definitionDescriptionParagraph(_ block: MarkdownBlock) -> String {
        let runs = renderInlineRuns(in: block.contentRange)
        return "<w:p><w:pPr><w:ind w:left=\"480\"/></w:pPr>\(runs)</w:p>"
    }

    // MARK: - Table of contents

    /// Renders the `[TOC]` directive as a list of the document's headings, each a
    /// linked to its heading bookmark and indented by level. The list is
    /// immediately navigable without requiring Word to update a TOC field.
    func tableOfContentsParagraphs() -> String {
        var output = "<w:p><w:pPr><w:pStyle w:val=\"Heading3\"/></w:pPr>\(MarkdownDOCXExporter.run("Contents", style: RunStyle()))</w:p>"
        for block in blocks {
            guard case .heading(let level) = block.kind,
                  let bookmark = headingBookmark(at: block.sourceRange.location) else { continue }
            let clamped = max(1, min(6, level))
            let indent = (clamped - 1) * 240
            var style = RunStyle()
            style.hyperlink = true
            let runs = renderInlineRuns(in: block.contentRange, style: style)
            let link = MarkdownDOCXExporter.bookmarkHyperlink(runs, to: bookmark)
            output += "<w:p><w:pPr><w:spacing w:after=\"0\"/><w:ind w:left=\"\(indent)\"/></w:pPr>\(link)</w:p>"
        }
        return output
    }

    // MARK: - Footnotes

    /// Renders a footnote definition (and any lazily continued lines) as a single
    /// numbered paragraph in the trailing endnote section, prefixed with the
    /// reference's number. Advances `index` past the definition's blocks.
    func footnoteDefinitionParagraphs(_ block: MarkdownBlock, blocks: [MarkdownBlock], index: inout Int) -> String {
        let label = footnoteLabel(of: block) ?? ""
        let number = footnoteNumberText(for: label)
        var runEnd = index + 1
        // Absorb indented continuation lines belonging to the definition.
        while runEnd < blocks.count {
            if case .paragraph = blocks[runEnd].kind, leadingWhitespaceCount(blocks[runEnd].contentRange) >= 2 {
                runEnd += 1
            } else {
                break
            }
        }
        var marker = RunStyle()
        marker.superscript = true
        var runs = MarkdownDOCXExporter.run(number + " ", style: marker)
        runs += renderInlineRuns(in: block.contentRange)
        for continuation in blocks[(index + 1)..<runEnd] {
            runs += "<w:r><w:br/></w:r>" + renderInlineRuns(in: continuation.contentRange)
        }
        index = runEnd
        return "<w:p><w:pPr><w:spacing w:after=\"0\"/></w:pPr>\(runs)</w:p>"
    }

    private func footnoteLabel(of block: MarkdownBlock) -> String? {
        guard let markupRange = block.markupRange else { return nil }
        let markup = substring(markupRange)
        guard markup.hasPrefix("[^"), let closing = markup.firstIndex(of: "]") else { return nil }
        let start = markup.index(markup.startIndex, offsetBy: 2)
        return String(markup[start..<closing])
    }

    private func leadingWhitespaceCount(_ range: NSRange) -> Int {
        MarkdownListIndent.leadingWhitespaceColumns(of: range, in: nsSource)
    }
}
