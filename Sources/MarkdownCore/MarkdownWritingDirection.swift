import Foundation

/// The direction in which a stretch of Markdown text runs.
public enum MarkdownWritingDirection: Equatable, Sendable {
    case leftToRight
    case rightToLeft

    /// The direction of the first letter in `range`, or nil when it has none. Code, formulas, tags,
    /// and the markers of tasks, callouts, and footnotes do not decide the direction of a sentence.
    public static func ofFirstLetter(in source: NSString, range: NSRange) -> MarkdownWritingDirection? {
        let end = min(NSMaxRange(range), source.length)
        var index = range.location
        while index < end {
            let unit = source.character(at: index)
            if let next = endOfSkippedMarkup(at: index, unit: unit, in: source, before: end) {
                index = next
                continue
            }
            if isRightToLeft(unit) { return .rightToLeft }
            var length = 1
            var scalar = Unicode.Scalar(unit)
            if scalar == nil, index + 1 < end, UTF16.isLeadSurrogate(unit) {
                length = 2
                scalar = UTF16.decode(UTF16.EncodedScalar([unit, source.character(at: index + 1)]))
            }
            if let scalar, isLetter(scalar) { return .leftToRight }
            index += length
        }
        return nil
    }

    /// Whether the first letter of `text` runs from right to left.
    public static func startsAtRight(_ text: String) -> Bool {
        let source = text as NSString
        return ofFirstLetter(in: source, range: NSRange(location: 0, length: source.length)) == .rightToLeft
    }

    /// The direction of a table. Its first letter decides, as it does for a sentence.
    public static func ofTable(_ rows: some Sequence<[String]>) -> MarkdownWritingDirection {
        for text in rows.lazy.joined() {
            let source = text as NSString
            if let direction = ofFirstLetter(in: source, range: NSRange(location: 0, length: source.length)) {
                return direction
            }
        }
        return .leftToRight
    }

    /// Whether `range` holds any letter of a right-to-left script.
    public static func containsRightToLeftText(_ source: NSString, in range: NSRange) -> Bool {
        let end = min(NSMaxRange(range), source.length)
        var start = range.location
        var units = [unichar](repeating: 0, count: min(4096, max(0, end - start)))
        while start < end {
            let count = min(units.count, end - start)
            source.getCharacters(&units, range: NSRange(location: start, length: count))
            for index in 0..<count where units[index] >= 0x0590 && isRightToLeft(units[index]) { return true }
            start += count
        }
        return false
    }

    /// Hebrew, Arabic, and the scripts beside them. A lead surrogate stands for its whole block.
    private static func isRightToLeft(_ unit: unichar) -> Bool {
        switch unit {
        case 0x0660...0x0669, 0x06F0...0x06F9: false // Arabic digits also occur in other text.
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFC: true
        case 0xD802...0xD803, 0xD83A...0xD83B: true
        default: false
        }
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII { return (0x61...0x7A).contains(scalar.value | 0x20) }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }

    /// The end of code, a formula, a tag, a marker, or a link address that starts at `index`.
    private static func endOfSkippedMarkup(
        at index: Int, unit: unichar, in source: NSString, before end: Int
    ) -> Int? {
        func next(_ offset: Int) -> unichar { index + offset < end ? source.character(at: index + offset) : 0 }
        func after(_ closer: String, from start: Int) -> Int? {
            guard start < end else { return nil }
            let found = source.range(
                of: closer,
                options: .literal,
                range: NSRange(location: start, length: end - start)
            )
            return found.location == NSNotFound ? nil : NSMaxRange(found)
        }
        switch unit {
        case 0x60: // `
            var count = 1
            while next(count) == 0x60 { count += 1 }
            return after(String(repeating: "`", count: count), from: index + count) ?? index + count
        case 0x24: // $
            return after("$", from: index + 1)
        case 0x3C: // <
            let first = next(1)
            guard first == 0x2F || first == 0x21 || (0x61...0x7A).contains(first | 0x20) else { return nil }
            return after(">", from: index + 1)
        case 0x5B: // [
            let isTask = next(1) | 0x20 == 0x78 && next(2) == 0x5D
            guard isTask || next(1) == 0x21 && next(2) != 0x5B || next(1) == 0x5E else { return nil }
            return after("]", from: index + 1)
        case 0x5D where next(1) == 0x28: // ](
            return after(")", from: index + 2)
        default:
            return nil
        }
    }
}

public extension MarkdownBlock {
    /// Whether this block's line continues the text of the line before it.
    func continuesText(of previous: MarkdownBlock, in source: NSString) -> Bool {
        switch (previous.kind, kind) {
        case (.quote, .quote):
            true
        case (.quote, .paragraph):
            previous.quotedTextGoesOnBelow(in: source)
        case (.unorderedListItem, .paragraph), (.orderedListItem, .paragraph):
            previous.headingOfListItem(in: source) == nil
        case (.paragraph, .paragraph), (.footnoteDefinition, .paragraph),
             (.definitionDescription, .paragraph), (.taskListItem, .paragraph):
            true
        default:
            false
        }
    }

    /// The text after the marker that starts the block.
    internal var textRange: NSRange {
        guard let markupRange, markupRange.location == sourceRange.location else { return sourceRange }
        return NSRange(
            location: NSMaxRange(markupRange),
            length: max(0, NSMaxRange(sourceRange) - NSMaxRange(markupRange))
        )
    }
}

public extension MarkdownWritingDirection {
    /// The blocks that share one text, and so one direction, with the block at `index`.
    static func textGroup(
        around index: Int, in blocks: [MarkdownBlock], source: NSString
    ) -> ClosedRange<Int> {
        var first = index
        var last = index
        while first > 0, blocks[first].continuesText(of: blocks[first - 1], in: source) { first -= 1 }
        while last + 1 < blocks.count, blocks[last + 1].continuesText(of: blocks[last], in: source) { last += 1 }
        return first...last
    }

    /// The direction of a paragraph, heading, list item, or quote with all its lines.
    static func ofText(_ group: ClosedRange<Int>, in blocks: [MarkdownBlock], source: NSString) -> Self? {
        for block in blocks[group] {
            let text = block.textRange
            var start = text.location
            // Code in a quote does not decide the direction of the text around it.
            for code in block.quotedCodeRanges + [NSRange(location: NSMaxRange(text), length: 0)] {
                let part = NSRange(location: start, length: max(0, code.location - start))
                if let direction = ofFirstLetter(in: source, range: part) { return direction }
                start = max(start, NSMaxRange(code))
            }
        }
        return nil
    }
}
