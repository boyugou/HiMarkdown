import Foundation
import MarkdownCore

/// A single navigable entry in the document outline.
///
/// `sourceRange` spans the full heading block in the original Markdown source
/// (including any leading `#` markers or trailing setext underline). `title` is
/// the heading's display text with surrounding Markdown markup stripped.
public struct MarkdownOutlineItem: Identifiable, Equatable, Sendable {
    public var id: String {
        "\(sourceRange.location):\(sourceRange.length):\(level):\(title)"
    }

    public let level: Int
    public let title: String
    public let sourceRange: NSRange

    public init(level: Int, title: String, sourceRange: NSRange) {
        self.level = level
        self.title = title
        self.sourceRange = sourceRange
    }

    public static func == (lhs: MarkdownOutlineItem, rhs: MarkdownOutlineItem) -> Bool {
        lhs.level == rhs.level
            && lhs.title == rhs.title
            && lhs.sourceRange == rhs.sourceRange
    }
}

/// A single navigable link in the document, for the VoiceOver link rotor.
///
/// `sourceRange` spans the full link construct in the Markdown source
/// (`[text](url)`, `<http://…>`, a bare URL, etc.) so a jump can target the
/// whole thing; `contentRange` is the visible text a reader sees (the label of
/// `[label](url)`, or the URL itself for an autolink), used as the rotor's
/// landing range and read aloud; `label` is that visible text as a string, used
/// as the rotor item's spoken title. The rotor is navigation-only — it never
/// activates the link.
public struct MarkdownLinkItem: Identifiable, Equatable, Sendable {
    public var id: String {
        "\(sourceRange.location):\(sourceRange.length):\(contentRange.location):\(contentRange.length)"
    }

    public let sourceRange: NSRange
    public let contentRange: NSRange
    public let label: String

    public init(sourceRange: NSRange, contentRange: NSRange, label: String) {
        self.sourceRange = sourceRange
        self.contentRange = contentRange
        self.label = label
    }
}

/// Extracts a flat outline of headings (H1-H6) from Markdown source.
///
/// Walks the parsed block list, keeping only `.heading(level:)` blocks in
/// source order. Each item's title is the heading content with inline markup
/// stripped (so `# Project **v2**` lists as "Project v2") and surrounding
/// whitespace trimmed; both ATX (`# Foo`) and setext (`Foo\n===`) headings are
/// returned with their full block source range so the editor can scroll to the
/// heading's start.
public enum MarkdownOutline {
    /// Filters outline items to those whose title contains `query`
    /// (case- and diacritic-insensitive). An empty/whitespace query returns
    /// every item unchanged.
    public static func filter(_ items: [MarkdownOutlineItem], query: String) -> [MarkdownOutlineItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { matchRange(in: $0.title, query: trimmed) != nil }
    }

    /// The range of `title` that `query` matches, using the same case- and
    /// diacritic-insensitive containment as `filter`, so a filtered row can
    /// highlight exactly the matched run. Returns nil for an empty/whitespace
    /// query or no match. `query` is trimmed to match `filter`'s contract.
    public static func matchRange(in title: String, query: String) -> Range<String.Index>? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive])
    }

    /// Hierarchical section numbers for `items`, parallel to the input (one
    /// string per item). Numbering follows the *relative* nesting of headings
    /// rather than their absolute H-level, so a document that opens at `##`
    /// still starts at "1", and a jump from `#` straight to `###` numbers the
    /// deeper heading as a child ("1.1") instead of leaving a gap ("1.0.1").
    /// A pure presentation layer — the source headings are never renumbered.
    public static func sectionNumbers(for items: [MarkdownOutlineItem]) -> [String] {
        var path: [Int] = []        // current numbering components, e.g. [1, 2, 1]
        var componentLevels: [Int] = [] // the heading level each component represents
        var numbers: [String] = []
        numbers.reserveCapacity(items.count)
        for item in items {
            let level = item.level
            while let deepest = componentLevels.last, deepest > level {
                componentLevels.removeLast()
                path.removeLast()
            }
            if let deepest = componentLevels.last, deepest == level {
                path[path.count - 1] += 1
            } else {
                path.append(1)
                componentLevels.append(level)
            }
            numbers.append(path.map(String.init).joined(separator: "."))
        }
        return numbers
    }

    /// The heading adjacent to `anchorLocation` in the given direction, from an
    /// already-computed outline — shared by the keyboard jump-to-heading
    /// commands and the VoiceOver heading rotor, so both agree on what
    /// "next"/"previous" means. The previous heading ends before the anchor,
    /// so a caret already in the current heading can keep moving backward.
    public static func adjacentHeading(
        in items: [MarkdownOutlineItem],
        anchorLocation: Int,
        forward: Bool
    ) -> MarkdownOutlineItem? {
        if forward {
            return items.first { $0.sourceRange.location > anchorLocation }
        }
        return items.last { NSMaxRange($0.sourceRange) < anchorLocation }
    }

    /// Every navigable link in `document`, sorted by source position, for the
    /// VoiceOver link rotor. Covers the whole `.link` span family — inline
    /// `[text](url)`, reference-style links, angle-bracket and bare-URL and
    /// email autolinks — since the parser lowers all of them to
    /// `.link(destination:title:)`. Wikilinks (`[[…]]`) are a separate span
    /// kind that resolves to a sibling file rather than a URL, so they are not
    /// link-rotor targets. Links nested inside emphasis (`**[a](u)**`) are
    /// dropped from `document.spans` by containment dedup yet still render (and
    /// activate) as links, so they are folded back in from the undeduped nested
    /// pass — a link that looks navigable is navigable. Duplicates (a span
    /// present in both lists) are collapsed by source location.
    public static func linkItems(in document: ParsedMarkdown) -> [MarkdownLinkItem] {
        let ns = document.source as NSString
        var seenLocations = Set<Int>()
        var items: [MarkdownLinkItem] = []
        let nested = MarkdownParser().nestedLinkSpans(document.source, blocks: document.blocks)
        for span in document.spans + nested {
            guard case .link = span.kind else { continue }
            guard seenLocations.insert(span.sourceRange.location).inserted else { continue }
            let label = NSMaxRange(span.contentRange) <= ns.length && span.contentRange.length > 0
                ? ns.substring(with: span.contentRange)
                : ns.substring(with: span.sourceRange)
            items.append(MarkdownLinkItem(
                sourceRange: span.sourceRange,
                contentRange: span.contentRange,
                label: label.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        return items.sorted { $0.sourceRange.location < $1.sourceRange.location }
    }

    /// The link adjacent to `anchorLocation` in the given direction, from an
    /// already-computed link list — the link-rotor analogue of
    /// `adjacentHeading`, with identical semantics so both rotors behave the
    /// same way. `forward: true` finds the first link whose `sourceRange`
    /// starts strictly after `anchorLocation`; `forward: false` finds the last
    /// one strictly before it. Returns nil at the ends (VoiceOver owns any
    /// wraparound), matching the heading predicate.
    public static func adjacentLink(
        in items: [MarkdownLinkItem],
        anchorLocation: Int,
        forward: Bool
    ) -> MarkdownLinkItem? {
        if forward {
            return items.first { $0.sourceRange.location > anchorLocation }
        }
        return items.last { $0.sourceRange.location < anchorLocation }
    }

    public static func items(for text: String) -> [MarkdownOutlineItem] {
        var items: [MarkdownOutlineItem] = []
        scanHeadings(in: text) { item in
            items.append(item)
            return true
        }
        return items
    }

    /// Finds the first nonempty outline heading without scanning the document
    /// after it or building a complete outline on each edit.
    public static func firstTitledItem(for text: String) -> MarkdownOutlineItem? {
        var first: MarkdownOutlineItem?
        scanHeadings(in: text) { item in
            guard !item.title.isEmpty else { return true }
            first = item
            return false
        }
        return first
    }

    /// The outline and document naming use the same line scan so they agree
    /// without running the full block and inline parser for these UI updates.
    private static func scanHeadings(in text: String, visit: (MarkdownOutlineItem) -> Bool) {
        let ns = text as NSString
        let length = ns.length
        guard length > 0 else { return }

        // Skip a leading YAML/TOML front-matter block so its closing `---`/`+++`
        // is not read as a setext underline (which would inject a phantom heading
        // pointing into the metadata). Mirrors the block parser's rule.
        var index = MarkdownFrontMatter.leadingBlockEnd(in: ns)
        var fence: (marker: Character, count: Int)?
        let parser = MarkdownParser()
        var inMath = false
        var inHTML = false
        var commentsMayClose = true
        var lastLineStart = 0
        var lastLineText: String? = nil

        while index < length {
            let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
            let lineContentEnd = lineContentEnd(in: ns, lineRange: lineRange)
            let contentRange = NSRange(location: lineRange.location, length: lineContentEnd - lineRange.location)
            let line = contentRange.length > 0 ? ns.substring(with: contentRange) : ""
            index = NSMaxRange(lineRange)

            if inHTML {
                inHTML = !line.allSatisfy { $0 == " " || $0 == "\t" }
                continue
            }
            if let opener = fence {
                if MarkdownParser.isFenceCloser(line, forOpener: opener) { fence = nil }
                continue
            }
            if !inMath, let opener = MarkdownParser.fenceOpener(inLine: line) {
                fence = opener
                lastLineText = nil
                continue
            }

            // Display-math `$$` block boundaries. A bare `$$` line toggles the
            // block; a complete single-line `$$…$$` equation is self-contained
            // and toggles nothing. Either way the lines are opaque math source,
            // so — like a code fence — heading detection is skipped and the
            // line cannot underline a setext heading. This mirrors the block
            // parser excluding math ranges from setext detection; without it a
            // bare `=` / `---` line inside a matrix or `aligned` body (e.g. the
            // `=` between two `\begin{pmatrix}` factors) is misread as a setext
            // underline, injecting a phantom heading into the outline.
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine == "$$" {
                inMath.toggle()
                lastLineText = nil
                continue
            }
            if inMath || isSingleLineMathBlock(trimmedLine) {
                lastLineText = nil
                continue
            }

            if trimmedLine.first == "<" {
                // A closed comment consumes its final line. An unmatched opener
                // is ordinary text, and no later opener can have a closer.
                if commentsMayClose, trimmedLine.hasPrefix("<!--") {
                    let opening = ns.range(of: "<!--", range: contentRange)
                    let start = NSMaxRange(opening)
                    let close = ns.range(of: "-->", range: NSRange(location: start, length: length - start))
                    if close.location != NSNotFound {
                        index = NSMaxRange(ns.lineRange(for: close))
                        lastLineText = nil
                        continue
                    }
                    commentsMayClose = false
                }
                if MarkdownParser.htmlBlockOpener(line) != nil {
                    inHTML = true
                    lastLineText = nil
                    continue
                }
            }

            if trimmedLine.first == "#" || trimmedLine.first == "\u{FEFF}",
               let heading = parser.parseATXHeadingLine(line),
               case .heading(let level) = heading.kind {
                let title = (line as NSString).substring(with: heading.contentRange)
                    .trimmingCharacters(in: .whitespaces)
                guard visit(MarkdownOutlineItem(
                    level: level,
                    title: stripInlineMarkup(title),
                    sourceRange: contentRange
                )) else { return }
            } else if let level = setextLevel(of: trimmedLine), let prev = lastLineText, isSetextContentLine(prev) {
                let range = NSRange(location: lastLineStart, length: lineContentEnd - lastLineStart)
                guard visit(MarkdownOutlineItem(level: level, title: stripInlineMarkup(prev), sourceRange: range))
                else { return }
            }

            lastLineText = line
            lastLineStart = lineRange.location
        }
    }

    /// End-of-content offset for a line range, stripping the trailing line
    /// terminator so substring extraction doesn't include `\n` / `\r\n`.
    private static func lineContentEnd(in ns: NSString, lineRange: NSRange) -> Int {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location {
            let prev = ns.character(at: end - 1)
            if prev == 0x0A || prev == 0x0D { end -= 1 } else { break }
        }
        return end
    }

    private static func setextLevel(of trimmed: String) -> Int? {
        if trimmed.first == "=", trimmed.allSatisfy({ $0 == "=" }) { return 1 }
        // A single `-` (or `- `) is an empty unordered list item to the block
        // parser, not a setext underline, so it can never underline a heading.
        // Only a run of 2+ dashes (which the bullet parser rejects, since the
        // second dash is not whitespace) is a real H2 underline.
        if trimmed.first == "-", !trimmed.dropFirst().isEmpty, trimmed.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    /// Whether `line` could be the *content* of a setext heading. The block
    /// parser only promotes a `.paragraph` block to a setext heading, so a line
    /// that begins another block kind — a list item, blockquote, ATX heading,
    /// thematic break, or indented code — can never be underlined into a heading.
    /// The outline's line scanner must apply the same gate or it lists phantom
    /// headings like `- item` when the next line is an empty `- ` bullet.
    private static func isSetextContentLine(_ line: String) -> Bool {
        guard !line.isEmpty else { return false }
        // Indented code (4+ leading spaces or a leading tab) is not a paragraph.
        var spaces = 0
        var rest = Substring(line)
        while let c = rest.first, c == " " { rest = rest.dropFirst(); spaces += 1 }
        if spaces >= 4 { return false }
        if rest.first == "\t" { return false }
        guard let first = rest.first else { return false }
        // Blockquote / ATX heading.
        if first == ">" || first == "#" { return false }
        // Thematic break (3+ of -, *, _).
        let breakMarkers = rest.filter { $0 != " " && $0 != "\t" }
        if breakMarkers.count >= 3,
           (breakMarkers.allSatisfy { $0 == "-" }
               || breakMarkers.allSatisfy { $0 == "*" }
               || breakMarkers.allSatisfy { $0 == "_" }) {
            return false
        }
        // Unordered/task bullet: -, *, + followed by whitespace or end of line.
        if first == "-" || first == "*" || first == "+" {
            let afterMarker = rest.dropFirst()
            if afterMarker.isEmpty || afterMarker.first == " " || afterMarker.first == "\t" {
                return false
            }
        }
        // Ordered list marker: digits then . or ) then whitespace or end of line.
        let digits = rest.prefix { $0.isNumber }
        if !digits.isEmpty {
            let afterDigits = rest.dropFirst(digits.count)
            if let sep = afterDigits.first, sep == "." || sep == ")" {
                let afterSep = afterDigits.dropFirst()
                if afterSep.isEmpty || afterSep.first == " " || afterSep.first == "\t" {
                    return false
                }
            }
        }
        return true
    }

    /// Whether `trimmed` is a complete single-line `$$…$$` display equation
    /// (non-empty body between the fences), which stands on its own rather than
    /// opening or closing a multi-line math block. Mirrors the block parser's
    /// single-line math rule.
    private static func isSingleLineMathBlock(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$"), trimmed.count >= 4 else { return false }
        return !trimmed.dropFirst(2).dropLast(2).isEmpty
    }

    /// Cheap inline-markup stripper that handles the patterns we care about
    /// in outline titles: emphasis/strong/strike/highlight delimiters, inline
    /// code backticks, link `[text](url)` (keep text), image `![alt](url)`
    /// (keep alt). Loose by design; an outline title does not need full
    /// CommonMark fidelity.
    private static func stripInlineMarkup(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        var s = text
        s = s.replacingOccurrences(of: "`", with: "")
        for delim in ["***", "___", "**", "__", "~~", "==", "*", "_"] {
            s = s.replacingOccurrences(of: delim, with: "")
        }
        // Drop image `![…](…)` and link `[…](…)`, keep the inner text.
        s = collapseBracketedLinks(in: s)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collapseBracketedLinks(in text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            let bracketStart: String.Index
            if c == "!", text.index(after: i) < text.endIndex, text[text.index(after: i)] == "[" {
                bracketStart = text.index(after: i)
            } else if c == "[" {
                bracketStart = i
            } else {
                result.append(c)
                i = text.index(after: i)
                continue
            }
            if let bracketEnd = text[bracketStart...].firstIndex(of: "]"),
               text.index(after: bracketEnd) < text.endIndex,
               text[text.index(after: bracketEnd)] == "(",
               let parenEnd = text[bracketEnd...].firstIndex(of: ")") {
                let inner = text[text.index(after: bracketStart)..<bracketEnd]
                result.append(contentsOf: inner)
                i = text.index(after: parenEnd)
            } else {
                result.append(c)
                i = text.index(after: i)
            }
        }
        return result
    }
}
