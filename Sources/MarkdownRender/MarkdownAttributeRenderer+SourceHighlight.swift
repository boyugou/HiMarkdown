import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Source Code Mode presents the original Markdown with syntax colors.
    func renderPlain(_ text: String, width: CGFloat) -> NSAttributedString {
        renderSourceHighlighted(text, width: width)
    }

    /// Renders the Markdown source for Source Code Mode as lightly syntax-tinted
    /// monospace text. Every character stays literally visible (source fidelity —
    /// the string equals the bytes on disk); only color and font traits change,
    /// so the raw document reads as structured source — headings, code, quotes,
    /// list markers, and inline `**`/`_`/`` ` ``/`[]()` markup carry cues — rather
    /// than a flat wall of identical plain text.
    func renderSourceHighlighted(_ text: String, width: CGFloat) -> NSAttributedString {
        let gutterWidth = sourceLineNumberGutterWidth(for: text)
        let attributed = sourceHighlighting(text, gutterWidth: gutterWidth)
        applySourceLineNumbers(to: attributed, gutterWidth: gutterWidth)
        return attributed
    }

    /// Native editors can draw numbers from their live text-storage line index
    /// while highlighting is debounced.
    func sourceHighlighting(_ text: String, gutterWidth: CGFloat) -> NSMutableAttributedString {
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: sourceTypingAttributes(gutterWidth: gutterWidth)
        )
        guard attributed.length > 0 else { return attributed }

        let document = parser.parse(text)
        applySourceBlockTint(document.blocks, to: attributed)
        applySourceSpanTint(document.spans, to: attributed)
        return attributed
    }

    func sourceTypingAttributes(gutterWidth: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        // Reserve the left gutter on every line (including soft-wrapped
        // continuations) so the source text clears the line-number column.
        paragraph.firstLineHeadIndent = gutterWidth
        paragraph.headIndent = gutterWidth
        // Source is code: its first column stays at the left in every interface.
        paragraph.baseWritingDirection = .leftToRight
        paragraph.alignment = .left

        return [
            .font: codeFont(ofSize: CGFloat(settings.bodyFontSize)),
            .foregroundColor: settings.palette.color(.text),
            .paragraphStyle: paragraph
        ]
    }

    /// Width reserved for the source-mode line-number gutter, sized to the digit
    /// count of the last line so the numbers right-align without clipping.
    func sourceLineNumberGutterWidth(for text: String) -> CGFloat {
        let source = text as NSString
        var lineCount = 1, start = 0
        while start < source.length {
            var end = 0, contentsEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: start, length: 0))
            if end > contentsEnd { lineCount += 1 }
            start = end
        }
        return sourceLineNumberGutterWidth(lineCount: lineCount)
    }

    func sourceLineNumberGutterWidth(lineCount: Int) -> CGFloat {
        let digits = max(2, String(lineCount).count)
        let digitWidth = ("0" as NSString)
            .size(withAttributes: [.font: PlatformFont.monospacedDigitSystemFont(
                ofSize: max(9, CGFloat(settings.bodyFontSize) - 6),
                weight: .regular
            )]).width
        return ceil(CGFloat(digits) * digitWidth) + 20
    }

    private func applySourceLineNumbers(to attributed: NSMutableAttributedString, gutterWidth: CGFloat) {
        let source = attributed.string as NSString
        let color = codeLineNumberColor()
        var lineNumber = 1
        var location = 0
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            attributed.addAttribute(
                .hiMarkdownSourceLineNumbers,
                value: MarkdownCodeLineNumberStyle(color: color, gutterWidth: gutterWidth, lineNumber: lineNumber),
                range: lineRange
            )
            location = NSMaxRange(lineRange)
            lineNumber += 1
        }
    }

    private func applySourceBlockTint(_ blocks: [MarkdownBlock], to attributed: NSMutableAttributedString) {
        var hasTable = false
        var quoteCount = 0
        for block in blocks {
            switch block.kind {
            case .heading:
                tintSource(.heading, block.contentRange, in: attributed)
                applySourceTrait(.bold, block.contentRange, in: attributed)
                tintMarkup(block.markupRange, in: attributed)
            case .fencedCodeBlock:
                tintSource(.codeText, block.sourceRange, in: attributed)
                attributed.addAttribute(
                    .hiMarkdownSourceFenceOrigin,
                    value: block.sourceRange.location,
                    range: block.sourceRange
                )
            case .indentedCodeBlock, .mathBlock:
                tintSource(.codeText, block.sourceRange, in: attributed)
            case .fencedCodeDelimiter, .mathBlockDelimiter, .thematicBreak,
                 .frontMatter, .htmlComment, .htmlBlock, .referenceDefinition,
                 .tableOfContents, .footnoteDefinition:
                tintSource(.secondaryText, block.sourceRange, in: attributed)
            case .tableHeaderRow, .tableSeparatorRow, .tableDataRow:
                hasTable = true
                if block.kind == .tableSeparatorRow { tintSource(.secondaryText, block.sourceRange, in: attributed) }
            case .quote:
                quoteCount += 1
                tintSource(.secondaryText, block.markupRange, in: attributed)
            case .unorderedListItem, .orderedListItem, .taskListItem, .alert:
                tintSource(.accent, block.markupRange, in: attributed)
            default:
                break
            }
        }

        // Source mode has no rendered block index. Keep only the parsed
        // intervals needed by the table commands, never a second document.
        if hasTable {
            for table in tableRuns(in: blocks) {
                guard let last = table.rows.last else { continue }
                let range = NSUnionRange(table.carrier.sourceRange, last.sourceRange)
                attributed.addAttribute(.hiMarkdownSourceTable, value: true, range: range)
            }
        }
        if quoteCount >= 2, attributed.string.utf8.contains(0x7C) {
            markQuotedSourceTables(in: blocks, attributed: attributed)
        }
    }

    private func applySourceSpanTint(_ spans: [MarkdownSpan], to attributed: NSMutableAttributedString) {
        for span in spans {
            switch span.kind {
            case .strong:
                applySourceTrait(.bold, span.contentRange, in: attributed)
            case .emphasis:
                applySourceTrait(.italic, span.contentRange, in: attributed)
            case .strongEmphasis:
                applySourceTrait(.bold, span.contentRange, in: attributed)
                applySourceTrait(.italic, span.contentRange, in: attributed)
            case .code, .inlineMath:
                tintSource(.codeText, span.sourceRange, in: attributed)
            case .link, .image, .wikilink, .footnoteReference:
                tintSource(.link, span.contentRange, in: attributed)
            case .strikethrough, .highlight, .hashtag, .emoji, .subscriptText,
                 .superscriptText, .htmlUnderline, .htmlInlineTag, .ruby:
                tintSource(.accent, span.contentRange, in: attributed)
            default:
                break
            }
            // Dim the delimiters of every styled span so the markup recedes
            // behind its content while staying legible.
            tintMarkup(span.openingMarkupRange, in: attributed)
            tintMarkup(span.closingMarkupRange, in: attributed)
        }
    }

    private func tintSource(_ role: ThemeColorToken, _ range: NSRange?, in attributed: NSMutableAttributedString) {
        guard let clamped = clampToContents(range, in: attributed) else { return }
        attributed.addAttribute(.foregroundColor, value: settings.palette.color(role), range: clamped)
    }

    private func tintMarkup(_ range: NSRange?, in attributed: NSMutableAttributedString) {
        guard let clamped = clampToContents(range, in: attributed) else { return }
        attributed.addAttribute(
            .foregroundColor,
            value: settings.palette.color(.secondaryText).withAlphaComponent(0.7),
            range: clamped
        )
    }

    private func applySourceTrait(
        _ traits: PlatformFontTraits,
        _ range: NSRange?,
        in attributed: NSMutableAttributedString
    ) {
        guard let clamped = clampToContents(range, in: attributed) else { return }
        attributed.enumerateAttribute(.font, in: clamped) { value, subRange, _ in
            let font = (value as? PlatformFont) ?? codeFont(ofSize: CGFloat(settings.bodyFontSize))
            attributed.addAttribute(.font, value: font.applying(traits), range: subRange)
        }
        if traits.contains(.italic) { SyntheticItalic.apply(to: attributed, range: clamped) }
    }

    private func clampToContents(_ range: NSRange?, in attributed: NSMutableAttributedString) -> NSRange? {
        guard let range, range.location != NSNotFound, range.length > 0 else { return nil }
        let bounds = NSRange(location: 0, length: attributed.length)
        let clamped = NSIntersectionRange(range, bounds)
        return clamped.length > 0 ? clamped : nil
    }
}
