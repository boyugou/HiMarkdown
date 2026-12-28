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
        output += quoteParagraphs(MarkdownQuotedCodeFence.alertBodyRows(in: block.contentRange, source: nsSource))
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

    /// The notes that the text refers to, in the order of their numbers.
    func footnoteParagraphs(_ notes: [(label: String, runs: String)]) -> String {
        var numbered: [Int: String] = [:]
        for note in notes {
            guard let number = footnoteNumber(of: note.label), numbered[number] == nil else { continue }
            var marker = RunStyle()
            marker.superscript = true
            numbered[number] = "<w:p><w:pPr><w:spacing w:after=\"0\"/></w:pPr>"
                + MarkdownDOCXExporter.run("\(number) ", style: marker) + note.runs + "</w:p>"
        }
        return numbered.sorted { $0.key < $1.key }.map(\.value).joined()
    }

    /// The text of a note with the indented lines below it. Advances `index` past them.
    func footnote(at index: inout Int) -> (label: String, runs: String)? {
        let block = blocks[index]
        let (continuation, end) = blocks.footnoteContinuation(after: index, in: nsSource)
        index = end
        guard let label = block.footnoteLabel(in: nsSource) else { return nil }
        var runs = renderInlineRuns(in: block.contentRange)
        for line in continuation where !line.isEmpty {
            runs += "<w:r><w:br/></w:r>" + renderInlineString(line, style: RunStyle(), depth: 0)
        }
        return (label, runs)
    }
}
