import MarkdownCore
import PlatformKit

enum StructuralHTMLTag { case opening, closing }

public extension MarkdownAttributeRenderer {
    /// Tags whose raw HTML block renders richly in the editor: the structural tag
    /// lines collapse and the wrapped content renders styled. Every other
    /// allow-listed block tag (`<div>`, `<section>`, custom containers, …) falls
    /// through to plain dim source via `metadataBlockAttributes()`.
    ///
    /// - `details` / `summary`: a disclosure section whose summary becomes a bold
    ///   title.
    /// - `figure` / `figcaption`: a captioned figure whose caption renders as
    ///   centered, smaller, italic secondary text.
    static let richStructuralHTMLOpenerTags: Set<String> = ["details", "figure"]

    /// Styles a raw HTML block whose opener is a rich structural tag (`<details>`
    /// or `<figure>`), concealing the structural markup so the block reads as a
    /// rendered section. Returns `true` when the block was recognized and styled,
    /// `false` otherwise (so the caller falls back to plain raw-HTML styling).
    ///
    /// `<details>` and `<figure>` each parse as raw HTML. `<details>` spans
    /// multiple blocks — the opener (with an optional `<summary>…</summary>`) runs
    /// to the first blank line, the body between the tags is ordinary Markdown,
    /// and `</details>` is its own trailing `.htmlBlock`. `<figure>` with no
    /// interior blank line is a single block holding its opener, `<figcaption>`,
    /// and closer lines.
    ///
    /// Only attributes are added; the source string is never changed. Markdown
    /// inside the concealed inner text (`**bold**` in a summary, a caption) is not
    /// reparsed — styling is applied by font over the literal characters.
    func applyStructuralHTMLBlockIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String
    ) -> Bool {
        let ns = source as NSString
        let blockRange = block.sourceRange
        guard blockRange.location != NSNotFound,
              NSMaxRange(blockRange) <= ns.length else {
            return false
        }

        let firstLine = firstLineRange(of: blockRange, in: ns)
        let firstLineText = ns.substring(with: firstLine)
        let trimmedFirst = trimmedLeadingSpaces(firstLineText)

        // A standalone closer line (`</details>` / `</figure>`) is its own trailing
        // block; collapse it so it leaves no gap.
        if isStructuralCloserTag(trimmedFirst) {
            hideTag(startingLine: firstLine, in: attributed, source: ns)
            return true
        }

        if isStructuralOpenerTag(trimmedFirst, named: "details") {
            let tagEnd = hideTag(startingLine: firstLine, in: attributed, source: ns)
            // Compact form (`</details>` on the last line of the same block, with no
            // blank line splitting it into its own trailing block — a common
            // compact authoring style): collapse that closer here too, or it leaks
            // as a literal `</details>` line. The blank-line-separated form is
            // handled by the standalone-closer branch above.
            hideTrailingCloser(in: attributed, blockRange: blockRange, source: ns)
            applyInnerTagStyle(
                to: attributed, blockRange: blockRange, after: tagEnd, source: ns,
                openTag: "<summary>", closeTag: "</summary>", inner: summaryInnerAttributes()
            )
            return true
        }

        if isStructuralOpenerTag(trimmedFirst, named: "figure") {
            // A `<figure>` with no interior blank is one block holding the opener,
            // `<figcaption>`, and `</figure>`. Collapse the opener and any closer
            // line within the block, and style the figcaption inner text.
            let tagEnd = hideTag(startingLine: firstLine, in: attributed, source: ns)
            hideTrailingCloser(in: attributed, blockRange: blockRange, source: ns)
            applyInnerTagStyle(
                to: attributed, blockRange: blockRange, after: tagEnd, source: ns,
                openTag: "<figcaption>", closeTag: "</figcaption>", inner: figcaptionInnerAttributes()
            )
            return true
        }

        return false
    }

    /// Bold body-color title for a `<summary>`.
    private func summaryInnerAttributes() -> [NSAttributedString.Key: Any] {
        [
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .bold),
            .foregroundColor: settings.palette.color(.text)
        ]
    }

    /// Caption styling for a `<figcaption>`: centered, a touch smaller than body,
    /// italic, in the secondary text color so it reads as a caption rather than
    /// body prose.
    private func figcaptionInnerAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        paragraph.alignment = .center
        return [
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize) - 2, traits: .italic),
            .foregroundColor: settings.palette.color(.secondaryText),
            .paragraphStyle: paragraph
        ]
    }

    /// Conceals a `<tag>…</tag>` pair within the block (after the opener) and
    /// applies `inner` styling to the wrapped text, if the pair is present. Markdown
    /// inside is not reparsed; the styling rides over the literal characters.
    private func applyInnerTagStyle(
        to attributed: NSMutableAttributedString,
        blockRange: NSRange,
        after searchStart: Int,
        source ns: NSString,
        openTag: String,
        closeTag: String,
        inner: [NSAttributedString.Key: Any]
    ) {
        guard searchStart < NSMaxRange(blockRange) else { return }

        let openScope = NSRange(location: searchStart, length: NSMaxRange(blockRange) - searchStart)
        let openRange = ns.range(of: openTag, options: [.caseInsensitive], range: openScope)
        guard openRange.location != NSNotFound else { return }

        let afterOpen = NSMaxRange(openRange)
        let closeScope = NSRange(location: afterOpen, length: NSMaxRange(blockRange) - afterOpen)
        let closeRange = ns.range(of: closeTag, options: [.caseInsensitive], range: closeScope)
        guard closeRange.location != NSNotFound else { return }

        concealRun(in: attributed, range: openRange)
        concealRun(in: attributed, range: closeRange)

        let innerRange = NSRange(location: afterOpen, length: closeRange.location - afterOpen)
        guard innerRange.length > 0 else { return }
        attributed.addAttributes(inner, range: innerRange)
        if (inner[.font] as? PlatformFont)?.isItalic == true {
            SyntheticItalic.apply(to: attributed, range: innerRange)
        }

        // A paragraph attribute (the caption's centered alignment) takes effect
        // from the paragraph's first character, so apply it across the whole line
        // the inner text sits on — not just the text between the tags — or the
        // leading indent and concealed open tag keep the line left-aligned. A
        // no-op for the summary, whose inner attributes carry no paragraph style.
        if let paragraphStyle = inner[.paragraphStyle] {
            let lineRange = ns.lineRange(for: innerRange)
            attributed.addAttribute(.paragraphStyle, value: paragraphStyle, range: lineRange)
        }
    }

    /// Hides the tag that starts `line`. The line takes no room if it holds nothing else. Text
    /// behind the tag, such as the summary in `<details><summary>Title</summary>`, stays visible.
    ///
    /// - Returns: Where the tag ends.
    @discardableResult
    private func hideTag(
        startingLine line: NSRange,
        in attributed: NSMutableAttributedString,
        source: NSString
    ) -> Int {
        guard let tag = tagRange(startingLine: line, source: source), holdsText(behind: tag, in: line, source: source)
        else {
            collapseStructuralLine(in: attributed, lineRange: line)
            return NSMaxRange(line)
        }
        let rest = NSRange(location: NSMaxRange(tag), length: NSMaxRange(line) - NSMaxRange(tag))
        let text = source.rangeOfCharacter(from: .whitespaces.inverted, range: rest).location
        concealRun(in: attributed, range: NSRange(location: tag.location, length: text - tag.location))
        return text
    }

    /// From the start of the line to the end of its first tag.
    private func tagRange(startingLine line: NSRange, source: NSString) -> NSRange? {
        let end = source.range(of: ">", range: line)
        return end.location == NSNotFound
            ? nil
            : NSRange(location: line.location, length: NSMaxRange(end) - line.location)
    }

    private func holdsText(behind tag: NSRange, in range: NSRange, source: NSString) -> Bool {
        let rest = NSRange(location: NSMaxRange(tag), length: NSMaxRange(range) - NSMaxRange(tag))
        return source.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, range: rest).location != NSNotFound
    }

    /// Whether an HTML block that starts with the closing tag of a disclosure or figure shows text.
    internal func showsText(behindClosingTagIn block: NSRange, source: NSString) -> Bool {
        guard let tag = tagRange(startingLine: firstLineRange(of: block, in: source), source: source) else {
            return false
        }
        return holdsText(behind: tag, in: block, source: source)
    }

    /// Hides the closing tag (`</figure>` etc.) at the end of a block that holds its own.
    private func hideTrailingCloser(
        in attributed: NSMutableAttributedString,
        blockRange: NSRange,
        source ns: NSString
    ) {
        var end = NSMaxRange(blockRange)
        while end > blockRange.location, [0x20, 0x09, 0x0A, 0x0D].contains(ns.character(at: end - 1)) { end -= 1 }
        let content = NSRange(location: blockRange.location, length: end - blockRange.location)
        let start = ns.range(of: "</", options: .backwards, range: content).location
        guard start != NSNotFound else { return }
        let line = NSIntersectionRange(ns.lineRange(for: NSRange(location: start, length: 0)), blockRange)
        let closer = NSRange(location: start, length: end - start)
        guard end <= NSMaxRange(line), isStructuralCloserTag(ns.substring(with: closer)) else { return }
        let before = NSRange(location: line.location, length: start - line.location)
        if ns.rangeOfCharacter(from: .whitespaces.inverted, range: before).location == NSNotFound {
            collapseStructuralLine(in: attributed, lineRange: line)
        } else {
            concealRun(in: attributed, range: closer)
        }
    }

    /// Conceals a run of source markup: clear color at a near-zero font size, so
    /// the tag characters take no visible space yet remain in the source string.
    private func concealRun(in attributed: NSMutableAttributedString, range: NSRange) {
        guard range.length > 0, NSMaxRange(range) <= attributed.length else { return }
        attributed.addAttributes([
            .foregroundColor: PlatformColor.clear,
            .font: MarkdownAttributeRenderer.concealedMarkupFont
        ], range: range)
    }

    /// Conceals a structural opener / closer tag line AND collapses it to near-zero
    /// height, so the tag leaves no blank gap in the rendered view. (Distinct from
    /// `concealRun`, which hides glyphs but keeps the line height — needed for the
    /// inner-text lines, whose summary/caption stays visible.)
    private func collapseStructuralLine(in attributed: NSMutableAttributedString, lineRange: NSRange) {
        guard lineRange.length > 0, NSMaxRange(lineRange) <= attributed.length else { return }
        let collapsed = NSMutableParagraphStyle()
        collapsed.maximumLineHeight = MarkdownAttributeRenderer.concealedMarkupFontSize
        collapsed.minimumLineHeight = MarkdownAttributeRenderer.concealedMarkupFontSize
        attributed.addAttributes([
            .foregroundColor: PlatformColor.clear,
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .paragraphStyle: collapsed
        ], range: lineRange)
    }

    /// Whether `line` starts or ends a disclosure or a figure. Such a line shows nothing itself.
    internal func structuralHTMLTag(ofLine line: String) -> StructuralHTMLTag? {
        let line = trimmedLeadingSpaces(line)
        guard line.hasPrefix("<") else { return nil }
        if isStructuralCloserTag(line) { return .closing }
        return Self.richStructuralHTMLOpenerTags.contains { isStructuralOpenerTag(line, named: $0) } ? .opening : nil
    }

    /// Whether the trimmed line opens `<name>` (case-insensitive) followed by `>`,
    /// whitespace (attributes such as `open`), `/`, or end of line. Excludes the
    /// matching closing tag `</name>`.
    private func isStructuralOpenerTag(_ trimmed: String, named name: String) -> Bool {
        let lower = trimmed.lowercased()
        let opener = "<" + name
        guard lower.hasPrefix(opener) else { return false }
        let after = lower.dropFirst(opener.count)
        guard let next = after.first else { return true }
        return next == ">" || next == " " || next == "\t" || next == "/"
    }

    /// Whether the trimmed line is a standalone closer (`</details>` / `</figure>`)
    /// for one of the rich structural tags.
    private func isStructuralCloserTag(_ trimmed: String) -> Bool {
        let lower = trimmed.lowercased()
        return MarkdownAttributeRenderer.richStructuralHTMLOpenerTags.contains {
            lower.hasPrefix("</" + $0)
        }
    }

    /// The range of the first source line within `range` (up to and including its
    /// terminating newline, if any), used to isolate the opener tag line.
    private func firstLineRange(of range: NSRange, in source: NSString) -> NSRange {
        var end = range.location
        let limit = NSMaxRange(range)
        while end < limit, source.character(at: end) != 0x0A {
            end += 1
        }
        if end < limit { end += 1 } // include the newline
        return NSRange(location: range.location, length: end - range.location)
    }

    private func trimmedLeadingSpaces(_ line: String) -> String {
        var s = Substring(line)
        while let c = s.first, c == " " || c == "\t" { s = s.dropFirst() }
        return String(s)
    }
}
