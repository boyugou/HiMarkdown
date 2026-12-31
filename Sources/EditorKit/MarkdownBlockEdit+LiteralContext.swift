import Foundation
import MarkdownCore

extension MarkdownBlockEditor {
    /// A key press can land on a delimiter, inside a block, or just outside
    /// it. The closing line needs the state above the line, while a selection
    /// inside the line needs the state after reading it.
    struct LiteralContext {
        private(set) var fenceAbove: MarkdownCodeFence?
        private(set) var fence: MarkdownCodeFence?
        private(set) var insideMath = false

        init(source: NSString, line: NSRange, caret: Int) {
            let end = caret > line.location ? NSMaxRange(line) : line.location
            guard end > 0 else { return }
            // A literal search skips the line-by-line walk in ordinary prose.
            // Include the entire current line when it participates, even for
            // a caret partway through a delimiter.
            let prefix = NSRange(location: 0, length: end)
            let hasMath = source.range(of: "$$", options: .literal, range: prefix).location != NSNotFound
            guard hasMath || source.range(of: "```", options: .literal, range: prefix).location != NSNotFound
                || source.range(of: "~~~", options: .literal, range: prefix).location != NSNotFound else { return }

            var scanner = MarkdownFenceScanner()
            var offset = 0
            while offset < end {
                if offset == line.location { fenceAbove = scanner.openFence }
                var next = 0
                var contentEnd = 0
                source.getLineStart(
                    nil,
                    end: &next,
                    contentsEnd: &contentEnd,
                    for: NSRange(location: offset, length: 0)
                )
                let content = NSRange(location: offset, length: contentEnd - offset)
                // A displayed equation absorbs every line up to the next
                // standalone $$, including lines that resemble code fences.
                let outsideCode = insideMath || scanner.enter(content, in: source) == .other
                if hasMath, outsideCode {
                    let start = offset + MarkdownListMarkerGeometry.leadingIndent(in: source, line: content).length
                    if start < contentEnd, source.character(at: start) == 0x24,
                       Self.isSourceLine(content, in: source),
                       MarkdownBlockEditor.isMathDelimiterLine(source.substring(with: content)) {
                        insideMath.toggle()
                    }
                }
                guard next > offset else { break }
                offset = next
            }
            if caret == line.location { fenceAbove = scanner.openFence }
            fence = scanner.openFence.flatMap { $0.location < caret ? $0 : nil }
        }

        // NSString also splits at visual separators such as U+2028. Only
        // CR and LF can separate a delimiter from the rest of a source line.
        private static func isSourceLine(_ content: NSRange, in source: NSString) -> Bool {
            func isBreak(_ index: Int) -> Bool {
                let unit = source.character(at: index)
                return unit == 0x0D || unit == 0x0A
            }
            return (content.location == 0 || isBreak(content.location - 1))
                && (NSMaxRange(content) == source.length || isBreak(NSMaxRange(content)))
        }
    }

    /// Code and display math take literal input between rendered snapshots.
    public static func isInsideLiteralBlock(source: NSString, before caret: Int) -> Bool {
        guard caret > 0, caret <= source.length else { return false }
        let line = source.lineRange(for: NSRange(location: caret, length: 0))
        let context = LiteralContext(source: source, line: line, caret: caret)
        return context.fence != nil || context.insideMath
    }
}
