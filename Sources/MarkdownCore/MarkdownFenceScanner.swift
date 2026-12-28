import Foundation

/// Follows the code fences of a document line by line with the rules of the block parser, for
/// editing commands that only need to know whether a place is inside code. It parses nothing else,
/// so a fence inside display math, a comment or indented code counts as well.
public struct MarkdownFenceScanner {
    public enum Line: Equatable, Sendable {
        case opensCode
        case closesCode
        case code
        case other
    }

    /// The fence whose code the next line belongs to, unless that line ends the code.
    public private(set) var openFence: MarkdownCodeFence?
    private var context = MarkdownLineContext()

    public init() {}

    /// The fence that is open above the line that starts at `limit`.
    public static func openFence(in source: NSString, before limit: Int) -> MarkdownCodeFence? {
        var scanner = MarkdownFenceScanner()
        var location = 0
        while location < limit {
            var next = 0
            var end = 0
            source.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: location, length: 0))
            scanner.enter(NSRange(location: location, length: end - location), in: source)
            guard next > location else { break }
            location = next
        }
        return scanner.openFence
    }

    /// The fence that `line` alone opens.
    public static func fence(onLine line: NSRange, in source: NSString) -> MarkdownCodeFence? {
        var scanner = MarkdownFenceScanner()
        scanner.enter(line, in: source)
        return scanner.openFence
    }

    /// Takes in the next line of the document, without its line break.
    @discardableResult
    public mutating func enter(_ line: NSRange, in source: NSString) -> Line {
        let end = NSMaxRange(line)
        let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line)
        let start = line.location + indent.length
        guard start < end else { return openFence == nil ? .other : .code }
        if let fence = openFence {
            if !fence.isOutsideItem(line, in: source) {
                guard fence.isClosed(by: line, in: source) else { return .code }
                openFence = nil
                return .closesCode
            }
            openFence = nil
        }

        let itemColumn = context.enterLine(atColumn: indent.column, in: source)
        switch source.character(at: start) {
        case 0x60, 0x7E, 0xFEFF:
            guard indent.length <= MarkdownCodeFence.maximumIndent
                || indent.column - itemColumn <= MarkdownCodeFence.maximumIndent else { return .other }
            openFence = MarkdownCodeFence(
                in: source, at: start, end: end, column: indent.column, itemColumn: itemColumn,
                endsWithItem: indent.length > MarkdownCodeFence.maximumIndent
            )
        case 0x2A, 0x2B, 0x2D, 0x30...0x39:
            guard let marker = MarkdownListMarkerGeometry(in: source, line: line) else { return .other }
            context.openItem(line)
            openFence = MarkdownCodeFence(behind: marker, in: source, line: line)
        default:
            break
        }
        return openFence == nil ? .other : .opensCode
    }
}

extension MarkdownCodeFence {
    /// The fence that opens a block of parsed code. Reads the document from its start, because a
    /// list item far above can hold the block.
    public init?(opening block: MarkdownBlock, in source: NSString) {
        guard case .fencedCodeBlock = block.kind, let markup = block.markupRange else { return nil }
        let line = source.lineRange(for: NSRange(location: markup.location, length: 0))
        guard let fence = MarkdownFenceScanner.openFence(in: source, before: NSMaxRange(line)),
              NSLocationInRange(fence.location, markup) else { return nil }
        self = fence
    }

    /// The fence behind the marker of a list item, as in `- ```swift`.
    public init?(startingItemOn line: NSRange, in source: NSString) {
        guard let marker = MarkdownListMarkerGeometry(in: source, line: line) else { return nil }
        self.init(behind: marker, in: source, line: line)
    }

    /// Whether a line at or below `location` closes the block.
    public func isClosed(in source: NSString, below location: Int) -> Bool {
        var location = location
        while location < source.length {
            var next = 0
            var end = 0
            source.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: location, length: 0))
            let line = NSRange(location: location, length: end - location)
            let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line)
            if indent.length < line.length {
                if isOutsideItem(line, in: source) { return false }
                if isClosed(by: line, in: source) { return true }
            }
            guard next > location else { break }
            location = next
        }
        return false
    }

    /// The run of markers that opens the block, which also closes it.
    public var text: String {
        String(repeating: marker == 0x7E ? "~" : "`", count: count)
    }
}
