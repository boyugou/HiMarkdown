import Foundation

extension MarkdownParser {
    /// Whether the slice begins and ends with a blank line or with the document itself, so that
    /// neither a block nor inline text goes on across its edges.
    func isBoundedByBlankLines(_ slice: NSRange, sliceBlocks: [MarkdownBlock], documentLength: Int) -> Bool {
        (slice.location == 0 || sliceBlocks.min { $0.sourceRange.location < $1.sourceRange.location }?.kind == .blank)
            && (NSMaxRange(slice) == documentLength
                || sliceBlocks.max { $0.sourceRange.location < $1.sourceRange.location }?.kind == .blank)
    }

    /// Whether the slice holds other kinds of blocks than before the edit. Lines beside it may
    /// then belong to another table, heading, definition or quote.
    func changesBlockKinds(_ sliceBlocks: [MarkdownBlock], prior: ParsedMarkdown, oldSlice: Range<Int>) -> Bool {
        func kinds(_ blocks: some Sequence<MarkdownBlock>) -> [String] {
            blocks.map { "\($0.kind)" }.sorted()
        }
        return kinds(sliceBlocks) != kinds(prior.blocks.lazy.filter { oldSlice.contains($0.sourceRange.location) })
    }

    /// Whether inline text inside the slice of an incremental parse can pair with text outside it.
    ///
    /// Inline constructs pair within one block, or across the soft breaks of consecutive paragraph
    /// lines or consecutive quote lines (`softBreakSpans`). So the slice stands alone unless such a
    /// run goes on across one of its edges, before the edit or after it, and the lines on the two
    /// sides hold characters that could open and close the same construct.
    func inlineRunCrossesSlice(
        nsSource: NSString,
        safeRange: NSRange,
        prior: ParsedMarkdown,
        oldSliceUpperBound: Int,
        sliceBlocks: [MarkdownBlock]
    ) -> Bool {
        var above: MarkdownBlock?
        var below: MarkdownBlock?
        var firstInside: MarkdownBlock?
        var lastInside: MarkdownBlock?
        func keepLast(_ block: MarkdownBlock, in slot: inout MarkdownBlock?) {
            if slot.map({ block.sourceRange.location >= $0.sourceRange.location }) ?? true { slot = block }
        }
        func keepFirst(_ block: MarkdownBlock, in slot: inout MarkdownBlock?) {
            if slot.map({ block.sourceRange.location < $0.sourceRange.location }) ?? true { slot = block }
        }
        for block in prior.blocks {
            let range = block.sourceRange
            if range.location < safeRange.location, NSMaxRange(range) <= safeRange.location {
                keepLast(block, in: &above)
            } else if range.location >= oldSliceUpperBound {
                keepFirst(block, in: &below)
            } else {
                keepFirst(block, in: &firstInside)
                keepLast(block, in: &lastInside)
            }
        }
        let firstNow = sliceBlocks.min { $0.sourceRange.location < $1.sourceRange.location }
        let lastNow = sliceBlocks.max { $0.sourceRange.location < $1.sourceRange.location }
        let joinsAbove = Self.share(above, firstNow) || Self.share(above, firstInside)
        let joinsBelow = Self.share(below, lastNow) || Self.share(below, lastInside)
        guard joinsAbove || joinsBelow else { return false }

        var parts: [InlineMarkers] = []
        if joinsAbove { parts.append(InlineMarkers(linesAbove: safeRange.location, in: nsSource)) }
        parts.append(InlineMarkers(nsSource, in: safeRange))
        if joinsBelow { parts.append(InlineMarkers(linesFrom: NSMaxRange(safeRange), in: nsSource)) }
        var seen: InlineMarkers = []
        for part in parts {
            if !seen.intersection(part).subtracting([.linkOpener, .linkCloser]).isEmpty { return true }
            if seen.contains(.linkOpener), part.contains(.linkCloser) { return true }
            seen.formUnion(part)
        }
        return false
    }

    /// Whether the line above the one at `location` ends with a backslash. It is a line break only
    /// if the text goes on below, so the two lines have to be parsed together.
    func followsBackslash(lineAt location: Int, in source: NSString) -> Bool {
        guard location > 0, location < source.length else { return false }
        var end = location
        while end > 0, [0x0A, 0x0D].contains(source.character(at: end - 1)), location - end < 2 { end -= 1 }
        return end > 0 && end < location && source.character(at: end - 1) == 0x5C
    }

    /// Whether two neighboring blocks are lines of one paragraph or one quote.
    private static func share(_ outside: MarkdownBlock?, _ inside: MarkdownBlock?) -> Bool {
        enum Run { case paragraph, quote }
        func run(_ block: MarkdownBlock?) -> Run? {
            switch block?.kind {
            case .paragraph: .paragraph
            case .quote, .alert: .quote
            default: nil
            }
        }
        guard let outside = run(outside), let inside = run(inside) else { return false }
        return outside == inside
    }
}

/// The characters in some lines that can open or close a construct on another line.
private struct InlineMarkers: OptionSet {
    let rawValue: UInt8
    static let star = Self(rawValue: 1 << 0)
    static let underscore = Self(rawValue: 1 << 1)
    static let tilde = Self(rawValue: 1 << 2)
    static let dollar = Self(rawValue: 1 << 3)
    static let backtick = Self(rawValue: 1 << 4)
    static let tag = Self(rawValue: 1 << 5)
    static let linkOpener = Self(rawValue: 1 << 6)
    static let linkCloser = Self(rawValue: 1 << 7)

    init(rawValue: UInt8) { self.rawValue = rawValue }

    init(_ source: NSString, in range: NSRange) {
        self = []
        for unit in source.substring(with: range).utf8 { insert(Self.marker(unit)) }
    }

    /// The lines from a blank line, which ends any run, down to `end`.
    init(linesAbove end: Int, in source: NSString) {
        var start = end
        while start > 0 {
            let line = source.lineRange(for: NSRange(location: start - 1, length: 0))
            guard !Self.isBlank(line, in: source) else { break }
            start = line.location
        }
        self.init(source, in: NSRange(location: start, length: end - start))
    }

    /// The lines from `start` down to a blank line.
    init(linesFrom start: Int, in source: NSString) {
        var end = start
        while end < source.length {
            let line = source.lineRange(for: NSRange(location: end, length: 0))
            guard !Self.isBlank(line, in: source) else { break }
            end = NSMaxRange(line)
        }
        self.init(source, in: NSRange(location: start, length: end - start))
    }

    private static func isBlank(_ line: NSRange, in source: NSString) -> Bool {
        source.substring(with: line).allSatisfy(\.isWhitespace)
    }

    private static func marker(_ byte: UInt8) -> Self {
        switch byte {
        case UInt8(ascii: "*"): .star
        case UInt8(ascii: "_"): .underscore
        case UInt8(ascii: "~"): .tilde
        case UInt8(ascii: "$"): .dollar
        case UInt8(ascii: "`"): .backtick
        case UInt8(ascii: "<"): .tag
        case UInt8(ascii: "["): .linkOpener
        case UInt8(ascii: ")"): .linkCloser
        default: []
        }
    }
}
