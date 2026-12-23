import MarkdownCore
import PlatformKit

extension MarkdownAttributeRenderer {
    /// Lays out each text in its own direction. The system aligns all text to the side where the
    /// interface starts, so an English document would sit on the right in an Arabic interface, and
    /// an Arabic one on the left in an English interface. Code and other source runs left to right.
    ///
    /// The result for a text depends on that text alone, so a partial render agrees with a full one.
    /// Without right-to-left text or interface nothing needs a style of its own.
    func applyWritingDirections(
        to attributed: NSMutableAttributedString,
        orderedBlocks blocks: [MarkdownBlock],
        source: String,
        restrictedTo: NSRange?
    ) {
        let ns = source as NSString
        let window = restrictedTo ?? NSRange(location: 0, length: ns.length)
        let isMirrored = settings.isRightToLeftInterface
        // The letter that turns a line in the window can be in a line above or below it.
        guard isMirrored || restrictedTo != nil
            || MarkdownWritingDirection.containsRightToLeftText(ns, in: window) else { return }

        var styles = DirectedParagraphStyles()
        var lists = MarkdownListIndent.DepthResolver(source: ns)
        var index = Self.firstBlockIndex(startingAtOrAfter: window.location, in: blocks)
        // A block of several lines can start above the window.
        while index > 0, NSMaxRange(blocks[index - 1].sourceRange) >= window.location { index -= 1 }
        while index < blocks.count, blocks[index].sourceRange.location <= NSMaxRange(window) {
            let group = MarkdownWritingDirection.textGroup(around: index, in: blocks, source: ns)
            let location = blocks[group.lowerBound].sourceRange.location
            let text = NSRange(
                location: location, length: NSMaxRange(blocks[group.upperBound].sourceRange) - location
            )
            index = group.upperBound + 1
            if standsInRightToLeftItem(blocks[group.lowerBound], blocks: blocks, source: ns, lists: &lists) {
                // The lines of the fences belong to the block around them, which moves them.
                switch blocks[group.lowerBound].kind {
                case .fencedCodeDelimiter, .mathBlockDelimiter: break
                default:
                    let indent = itemIndent(of: blocks[group.lowerBound], source: ns, lists: &lists)
                    mirror(attributed, in: NSIntersectionRange(ns.paragraphRange(for: text), window), indent: indent)
                }
                continue
            }
            guard isMirrored || MarkdownWritingDirection.containsRightToLeftText(ns, in: text) else { continue }

            let direction: MarkdownWritingDirection? = switch blocks[group.lowerBound].kind {
            case .blank, .thematicBreak, .tableOfContents: nil
            case .fencedCodeBlock, .fencedCodeDelimiter, .indentedCodeBlock, .mathBlock, .mathBlockDelimiter,
                 .frontMatter, .htmlComment, .htmlBlock, .referenceDefinition,
                 .tableHeaderRow, .tableSeparatorRow, .tableDataRow: .leftToRight
            default: MarkdownWritingDirection.ofText(group, in: blocks, source: ns)
            }
            // Left to right is what the system does by itself in a left-to-right interface.
            guard let direction, isMirrored || direction == .rightToLeft else { continue }
            var lines = NSIntersectionRange(ns.paragraphRange(for: text), window)
            if case .fencedCodeBlock = blocks[group.lowerBound].kind,
               blocks[group.lowerBound].startsWithinLine(of: ns) {
                // The line with the marker of the list item is not code.
                let item = NSMaxRange(ns.paragraphRange(for: NSRange(location: location, length: 0)))
                let start = max(lines.location, item)
                lines = NSRange(location: start, length: max(0, NSMaxRange(lines) - start))
            }
            var lineStart = lines.location
            while lineStart < NSMaxRange(lines) {
                let line = NSIntersectionRange(
                    ns.paragraphRange(for: NSRange(location: lineStart, length: 0)), lines
                )
                // A quote or callout can hold code.
                let isCode = attributed.containsAttribute(.hiMarkdownCodeBlock, in: line)
                if isCode, direction == .rightToLeft {
                    mirror(attributed, in: line, indent: 0)
                    lineStart = NSMaxRange(line)
                    continue
                }
                attributed.enumerateAttribute(.paragraphStyle, in: line) { value, run, _ in
                    let style = styles.style(value as? NSParagraphStyle, running: isCode ? .leftToRight : direction)
                    attributed.addAttribute(.paragraphStyle, value: style, range: run)
                }
                lineStart = NSMaxRange(line)
            }
        }
    }

    /// Whether `block` is source that runs left to right, in a list item that does not.
    private func standsInRightToLeftItem(
        _ block: MarkdownBlock, blocks: [MarkdownBlock], source: NSString,
        lists: inout MarkdownListIndent.DepthResolver
    ) -> Bool {
        switch block.kind {
        case .fencedCodeBlock, .fencedCodeDelimiter, .mathBlock, .mathBlockDelimiter, .htmlComment, .htmlBlock,
             .tableHeaderRow, .tableSeparatorRow, .tableDataRow: break
        default: return false
        }
        let start = block.sourceRange.location
        guard start < source.length, [0x20, 0x09].contains(source.character(at: start)),
              let item = lists.enclosure(ofLineAt: start) else { return false }
        let index = Self.firstBlockIndex(startingAtOrAfter: item.itemLocation, in: blocks)
        guard index < blocks.count else { return false }
        let group = MarkdownWritingDirection.textGroup(around: index, in: blocks, source: source)
        return MarkdownWritingDirection.ofText(group, in: blocks, source: source) == .rightToLeft
    }

    /// Moves source that runs left to right away from the right edge, where the text around it starts.
    ///
    /// - Parameter indent: How far lines without a panel stand in. A panel knows its own insets.
    private func mirror(_ attributed: NSMutableAttributedString, in range: NSRange, indent: CGFloat) {
        var panels: [(NSRange, MarkdownCodeBlockBackground)] = []
        attributed.enumerateAttribute(.hiMarkdownCodeBlock, in: range) { value, run, _ in
            if let panel = value as? MarkdownCodeBlockBackground { panels.append((run, panel)) }
        }
        let shift = panels.first.map { $0.1.leadingInset - $0.1.trailingInset } ?? indent
        for (run, panel) in panels { attributed.addAttribute(.hiMarkdownCodeBlock, value: panel.mirrored, range: run) }
        attributed.enumerateAttribute(.paragraphStyle, in: range) { value, run, _ in
            guard let style = (value as? NSParagraphStyle ?? .default).mutableCopy() as? NSMutableParagraphStyle
            else { return }
            // A drawing takes its place from the direction of its line.
            if attributed.containsAttribute(.hiMarkdownBlockImageGlyph, in: run) {
                style.baseWritingDirection = .rightToLeft
            } else {
                style.baseWritingDirection = .leftToRight
                style.alignment = .left
                // White space that is not code stood in the room that is gone now.
                if style.firstLineHeadIndent < shift {
                    narrowLeadingSpaces(in: attributed, lines: run, by: shift - style.firstLineHeadIndent)
                }
                style.firstLineHeadIndent = max(0, style.firstLineHeadIndent - shift)
                style.headIndent -= shift
                style.tailIndent -= shift
                style.tabStops = style.tabStops.map {
                    NSTextTab(textAlignment: $0.alignment, location: max(0, $0.location - shift))
                }
            }
            attributed.addAttribute(.paragraphStyle, value: style, range: run)
        }
    }

    private func narrowLeadingSpaces(in attributed: NSMutableAttributedString, lines: NSRange, by excess: CGFloat) {
        let source = attributed.string as NSString
        var location = lines.location
        while location < NSMaxRange(lines) {
            let line = NSIntersectionRange(source.lineRange(for: NSRange(location: location, length: 0)), lines)
            guard line.length > 0 else { return }
            var end = line.location
            while end < NSMaxRange(line), source.character(at: end) == 0x20 { end += 1 }
            let spaces = NSRange(location: line.location, length: end - line.location)
            if spaces.length > 0 {
                let kern = attributed.attribute(.kern, at: spaces.location, effectiveRange: nil) as? CGFloat ?? 0
                attributed.addAttribute(.kern, value: kern - excess / CGFloat(spaces.length), range: spaces)
            }
            location = NSMaxRange(line)
        }
    }
}

private extension NSAttributedString {
    func containsAttribute(_ key: NSAttributedString.Key, in range: NSRange) -> Bool {
        var found = false
        enumerateAttribute(key, in: range) { value, _, stop in
            guard value != nil else { return }
            found = true
            stop.pointee = true
        }
        return found
    }
}

public extension MarkdownRenderRange {
    /// The text around an edit of `lines` that shares their direction, with the lines next to it. Its
    /// first letter decides for all of it, and the edit can add that letter, remove it, or split the text.
    static func linesSharingDirection(
        withEditOf lines: NSRange, orderedBlocks blocks: [MarkdownBlock], source: NSString
    ) -> NSRange {
        let first = MarkdownAttributeRenderer.firstBlockIndex(startingAtOrAfter: lines.location, in: blocks) - 1
        let next = MarkdownAttributeRenderer.firstBlockIndex(startingAtOrAfter: NSMaxRange(lines), in: blocks)
        var result = lines
        for index in [first, next] where blocks.indices.contains(index) {
            let group = MarkdownWritingDirection.textGroup(around: index, in: blocks, source: source)
            result = NSUnionRange(result, NSUnionRange(
                blocks[group.lowerBound].sourceRange, blocks[group.upperBound].sourceRange
            ))
        }
        return source.paragraphRange(for: result.clamped(to: NSRange(location: 0, length: source.length)))
    }
}

/// Paragraph styles with a direction, one for each style they come from.
private struct DirectedParagraphStyles {
    private struct Key: Hashable {
        let style: NSParagraphStyle
        let isRightToLeft: Bool
    }

    private var styles: [Key: NSParagraphStyle] = [:]

    mutating func style(_ style: NSParagraphStyle?, running direction: MarkdownWritingDirection) -> NSParagraphStyle {
        let key = Key(style: style ?? .default, isRightToLeft: direction == .rightToLeft)
        if let known = styles[key] { return known }
        guard let directed = key.style.mutableCopy() as? NSMutableParagraphStyle else { return key.style }
        directed.baseWritingDirection = key.isRightToLeft ? .rightToLeft : .leftToRight
        if directed.alignment == .natural { directed.alignment = key.isRightToLeft ? .right : .left }
        styles[key] = directed
        return directed
    }
}
