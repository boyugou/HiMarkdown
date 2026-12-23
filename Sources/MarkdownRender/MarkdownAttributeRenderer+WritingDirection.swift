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
            let lines = NSIntersectionRange(ns.paragraphRange(for: text), window)
            var lineStart = lines.location
            while lineStart < NSMaxRange(lines) {
                let line = NSIntersectionRange(
                    ns.paragraphRange(for: NSRange(location: lineStart, length: 0)), lines
                )
                // A quote or callout can hold code.
                let isCode = attributed.containsAttribute(.hiMarkdownCodeBlock, in: line)
                attributed.enumerateAttribute(.paragraphStyle, in: line) { value, run, _ in
                    let style = styles.style(value as? NSParagraphStyle, running: isCode ? .leftToRight : direction)
                    attributed.addAttribute(.paragraphStyle, value: style, range: run)
                }
                lineStart = NSMaxRange(line)
            }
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
