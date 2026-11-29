import Foundation
import MarkdownCore
import MarkdownRender

/// Normalizes the visible numbers of ordered lists. Because ordered markers
/// render as their literal source text (`1.`, `2.`, …) rather than a computed
/// sequence, inserting, removing, or re-indenting an item leaves the source
/// numbers out of order on screen. This pass rewrites every ordered-list run so
/// its markers count up sequentially from the run's first number, returning only
/// the digit edits that actually change plus the caret mapped across them.
///
/// Runs are segmented from parsed blocks (not raw regex) so `1.` lines inside a
/// code fence are never mistaken for list items. Nesting is tracked with a stack
/// keyed by indentation: items at the same indentation and separator form one
/// run; a deeper item opens a nested run; a non-list, non-blank line ends every
/// run indented at least as far as that line (blank lines never end a run, so
/// loose lists stay one list). A run keeps its first item's number as the start,
/// so a list that begins at `3.` renumbers to `3. 4. 5.`.
public enum MarkdownOrderedListRenumber {
    public struct Result: Equatable {
        public let replacements: [Replacement]
        public let adjustedCaret: Int
    }

    public struct Replacement: Equatable {
        public let range: NSRange
        public let replacement: String
    }

    private struct Item {
        public let indent: Int
        public let separator: Character
        public let number: Int
        public let numberRange: NSRange
        /// Blockquote nesting depth (0 for unquoted items). Part of the run
        /// key so a quoted run never merges with an unquoted one whose total
        /// indentation happens to match.
        public var quoteDepth: Int = 0
    }

    private struct OpenRun {
        public let indent: Int
        public let separator: Character
        public let quoteDepth: Int
        public var items: [Item]
    }

    /// - Returns: the renumbering edits and the caret mapped across them, or nil
    ///   when every ordered run is already sequential.
    public static func renumber(text: NSString, blocks: [MarkdownBlock], caret: Int) -> Result? {
        let runs = segmentRuns(text: text, blocks: blocks)
        var replacements: [Replacement] = []
        for run in runs {
            guard let start = run.first?.number else { continue }
            for (offset, item) in run.enumerated() {
                let target = start + offset
                if target != item.number {
                    replacements.append(Replacement(range: item.numberRange, replacement: String(target)))
                }
            }
        }
        guard !replacements.isEmpty else { return nil }
        return Result(replacements: replacements, adjustedCaret: mappedCaret(caret, across: replacements))
    }

    private static func segmentRuns(text: NSString, blocks: [MarkdownBlock]) -> [[Item]] {
        var stack: [OpenRun] = []
        var completed: [[Item]] = []

        func closeRuns(deeperThanOrEqualTo indent: Int) {
            while let top = stack.last, top.indent >= indent {
                completed.append(top.items)
                stack.removeLast()
            }
        }

        func append(_ item: Item) {
            // A return to this indent ends any deeper (nested) runs first.
            while let top = stack.last, top.indent > item.indent {
                completed.append(top.items)
                stack.removeLast()
            }
            if let topIndex = stack.indices.last, stack[topIndex].indent == item.indent {
                if stack[topIndex].separator == item.separator, stack[topIndex].quoteDepth == item.quoteDepth {
                    stack[topIndex].items.append(item)
                } else {
                    completed.append(stack[topIndex].items)
                    stack[topIndex] = OpenRun(indent: item.indent, separator: item.separator, quoteDepth: item.quoteDepth, items: [item])
                }
            } else {
                stack.append(OpenRun(indent: item.indent, separator: item.separator, quoteDepth: item.quoteDepth, items: [item]))
            }
        }

        for block in blocks {
            switch block.kind {
            case .orderedListItem:
                guard let item = orderedItem(block, in: text) else {
                    closeRuns(deeperThanOrEqualTo: leadingWhitespaceLength(at: block.sourceRange.location, in: text))
                    continue
                }
                append(item)
            case .quote:
                // The quote continuation supports ordered lists inside
                // blockquotes (`> 1. one`), so renumbering follows it: the
                // quote marker run counts as indentation and the depth keys
                // the run, keeping quoted and unquoted lists separate.
                let run = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: text)
                if run.depth > 0,
                   var item = orderedItem(block, in: text, markerOffset: run.range.length) {
                    item.quoteDepth = run.depth
                    append(item)
                } else {
                    closeRuns(deeperThanOrEqualTo: leadingWhitespaceLength(at: block.sourceRange.location, in: text))
                }
            case .blank:
                continue
            default:
                closeRuns(deeperThanOrEqualTo: leadingWhitespaceLength(at: block.sourceRange.location, in: text))
            }
        }

        while let top = stack.last {
            completed.append(top.items)
            stack.removeLast()
        }
        return completed
    }

    private static let orderedMarkerPattern = #"^([ \t]*)([0-9]+)([.)])(?=[ \t]|$)"#

    /// `markerOffset` skips a leading prefix (a blockquote marker run) before
    /// matching the ordered marker; the offset counts toward `indent` so
    /// quote depth participates in run nesting like indentation does.
    private static func orderedItem(_ block: MarkdownBlock, in text: NSString, markerOffset: Int = 0) -> Item? {
        let lineRange = block.sourceRange
        guard lineRange.location >= 0, NSMaxRange(lineRange) <= text.length,
              markerOffset <= lineRange.length else { return nil }
        let scanRange = NSRange(location: lineRange.location + markerOffset, length: lineRange.length - markerOffset)
        let line = text.substring(with: scanRange) as NSString
        guard let regex = MarkdownRegexCache.regex(orderedMarkerPattern),
              let match = regex.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length)) else {
            return nil
        }
        let indent = markerOffset + match.range(at: 1).length
        let numberRange = match.range(at: 2)
        let separator = (line.substring(with: match.range(at: 3)) as String).first ?? "."
        guard let number = Int(line.substring(with: numberRange)) else { return nil }
        return Item(
            indent: indent,
            separator: separator,
            number: number,
            numberRange: NSRange(location: scanRange.location + numberRange.location, length: numberRange.length)
        )
    }

    private static func leadingWhitespaceLength(at location: Int, in text: NSString) -> Int {
        var length = 0
        var index = location
        while index < text.length {
            let character = text.character(at: index)
            if character == 0x20 || character == 0x09 {
                length += 1
                index += 1
            } else {
                break
            }
        }
        return length
    }

    private static func mappedCaret(_ caret: Int, across replacements: [Replacement]) -> Int {
        var adjusted = caret
        for replacement in replacements.sorted(by: { $0.range.location < $1.range.location }) {
            let delta = (replacement.replacement as NSString).length - replacement.range.length
            if NSMaxRange(replacement.range) <= caret {
                adjusted += delta
            } else if replacement.range.location < caret {
                adjusted = max(replacement.range.location, adjusted + delta)
            }
        }
        return adjusted
    }
}
