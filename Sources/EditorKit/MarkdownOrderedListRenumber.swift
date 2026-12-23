import Foundation
import MarkdownCore
import MarkdownRender

/// Normalizes the visible numbers of ordered lists. Because ordered markers
/// render as their literal source text (`1.`, `2.`, …) rather than a computed
/// sequence, inserting, removing, or re-indenting an item leaves the source
/// numbers out of order on screen. This pass rewrites affected ordered-list runs so
/// its markers count up sequentially from the run's authored start, returning only
/// the digit edits that actually change plus the caret mapped across them.
///
/// Runs are segmented from parsed blocks (not raw regex) so `1.` lines inside a
/// code fence are never mistaken for list items. Nesting is tracked with a stack
/// keyed by indentation: items at the same indentation and separator form one
/// run; a deeper item opens a nested run; a non-list, non-blank line ends every
/// run indented at least as far as that line (blank lines never end a run, so
/// loose lists stay one list). Removing or moving the first item of a run keeps
/// the run's starting number when its remaining items still form that list.
public enum MarkdownOrderedListRenumber {
    public struct Result: Equatable {
        public let replacements: [Replacement]
        public let adjustedSelection: NSRange
        public var adjustedCaret: Int { adjustedSelection.location }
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

    private typealias NumberedRun = (items: [Item], start: Int)

    /// - Returns: the renumbering edits and the caret mapped across them, or nil
    ///   when every ordered run is already sequential.
    public static func renumber(text: NSString, blocks: [MarkdownBlock], caret: Int) -> Result? {
        renumber(text: text, blocks: blocks, selection: NSRange(location: caret, length: 0))
    }

    public static func renumber(text: NSString, blocks: [MarkdownBlock], selection: NSRange) -> Result? {
        let runs = segmentRuns(text: text, blocks: blocks).map { (items: $0, start: $0[0].number) }
        return renumber(text: text, runs: runs, selection: selection)
    }

    /// Repairs runs that gained, lost, or moved items in this source edit. A
    /// surviving marker is identified by mapping its offset back through the
    /// replacement. This leaves independent lists and unchanged parent runs
    /// intact, and finds the surviving siblings even when the edit removed the
    /// entire item that triggered the repair.
    public static func renumberAfterEdit(
        _ edit: MarkdownBlockEdit,
        previousText: NSString,
        previousBlocks: [MarkdownBlock],
        text: NSString,
        blocks: [MarkdownBlock],
        selection: NSRange
    ) -> Result? {
        let removed = edit.replacementRange
        guard MarkdownSelectionRangeValidator.isValid(removed, in: previousText) else { return nil }
        let inserted = NSRange(location: removed.location, length: edit.replacementString.utf16.count)
        let delta = inserted.length - removed.length
        guard text.length == previousText.length + delta,
              text.substring(with: inserted).isLiterallyEqual(to: edit.replacementString),
              !previousText.substring(with: removed).isLiterallyEqual(to: edit.replacementString) else { return nil }

        let currentRuns = segmentRuns(text: text, blocks: blocks).sorted {
            $0[0].numberRange.location < $1[0].numberRange.location
        }
        guard !currentRuns.isEmpty else { return nil }
        let previousRuns = segmentRuns(text: previousText, blocks: previousBlocks)
        var previousMembership: [Int: (run: Int, item: Item)] = [:]
        var touchedPreviousRuns: Set<Int> = []
        for (index, run) in previousRuns.enumerated() {
            if touches(run, range: removed, in: previousText) { touchedPreviousRuns.insert(index) }
            for item in run {
                previousMembership[item.numberRange.location] = (index, item)
            }
        }

        var affectedRuns: [NumberedRun] = []
        var encounteredRuns: Set<Int> = []
        for run in currentRuns {
            let previousMembers = run.map { item -> (run: Int, item: Item)? in
                let digits = item.numberRange
                let previousLocation: Int
                if digits.upperBound <= inserted.location {
                    previousLocation = digits.location
                } else if digits.location >= inserted.upperBound {
                    previousLocation = digits.location - delta
                } else {
                    guard !edit.sourceLineOrigins.isEmpty else { return nil }
                    let lineStart = text.lineRange(for: digits).location
                    guard let origin = edit.sourceLineOrigins[lineStart] else { return nil }
                    previousLocation = origin + digits.location - lineStart
                }
                guard let previous = previousMembership[previousLocation],
                      previous.item.indent == item.indent,
                      previous.item.separator == item.separator,
                      previous.item.quoteDepth == item.quoteDepth else { return nil }
                return previous
            }

            let predecessors = Set(previousMembers.compactMap { $0?.run })
            let headOrigin = previousMembers[0]?.run
            // Only the leading surviving fragment inherits an old run's start.
            // A newly authored first marker or a merged run uses its own start.
            let originalRun = headOrigin.flatMap { index in
                predecessors.count == 1 && !encounteredRuns.contains(index) ? previousRuns[index] : nil
            }
            encounteredRuns.formUnion(predecessors)
            // A parse change can expose list syntax far away (e.g. deleting a
            // fence). Repair only runs with an old or new span at the edit.
            guard touches(run, range: inserted, in: text) || !predecessors.isDisjoint(with: touchedPreviousRuns) else {
                continue
            }
            if let originalRun, originalRun.count == run.count,
               zip(originalRun, previousMembers).allSatisfy({ $0.numberRange == $1?.item.numberRange }) {
                continue
            }
            affectedRuns.append((items: run, start: originalRun?[0].number ?? run[0].number))
        }
        return renumber(text: text, runs: affectedRuns, selection: selection)
    }

    private static func touches(_ run: [Item], range: NSRange, in text: NSString) -> Bool {
        let start = text.lineRange(for: run[0].numberRange).location
        let end = text.lineRange(for: run[run.count - 1].numberRange).upperBound
        if range.length == 0 { return start <= range.location && range.location < end }
        return start < range.upperBound && range.location < end
    }

    private static func renumber(text: NSString, runs: [NumberedRun], selection: NSRange) -> Result? {
        var replacements: [Replacement] = []
        var columnChanges: [Int: Int] = [:]
        for (run, start) in runs {
            for (offset, item) in run.enumerated() {
                let target = MarkdownListMarkerGeometry.orderedNumber(at: offset, startingAt: start)
                guard target != item.number else { continue }
                let digits = String(target)
                replacements.append(Replacement(range: item.numberRange, replacement: digits))
                if item.quoteDepth == 0, digits.utf16.count != item.numberRange.length,
                   let shift = contentColumnShift(for: item, newDigits: digits, in: text), shift != 0,
                   let body = MarkdownListIndentation.bodyRange(in: text, itemAt: item.numberRange.location),
                   body.length > 0 {
                    columnChanges[body.location, default: 0] += shift
                    columnChanges[NSMaxRange(body), default: 0] -= shift
                }
            }
        }
        guard !replacements.isEmpty else { return nil }
        replacements.append(contentsOf: bodyIndentReplacements(in: text, columnChanges: columnChanges))
        replacements.sort { $0.range.location < $1.range.location }
        let start = mappedCaret(selection.location, across: replacements)
        let end = selection.length == 0 ? start : mappedCaret(NSMaxRange(selection), across: replacements)
        return Result(replacements: replacements, adjustedSelection: NSRange(location: start, length: end - start))
    }

    private static func contentColumnShift(for item: Item, newDigits: String, in source: NSString) -> Int? {
        let line = source.lineRange(for: item.numberRange)
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        guard let old = MarkdownListMarkerGeometry(in: source, line: content) else { return nil }
        let original = source.substring(with: content) as NSString
        let edited = original.replacingCharacters(
            in: NSRange(location: item.numberRange.location - line.location, length: item.numberRange.length),
            with: newDigits
        ) as NSString
        return MarkdownListMarkerGeometry(in: edited, line: NSRange(location: 0, length: edited.length))
            .map { $0.contentColumn - old.contentColumn }
    }

    /// A digit-width change translates the owned body. When both a parent
    /// and a child's digits change, their offsets add on the shared lines.
    private static func bodyIndentReplacements(in source: NSString, columnChanges: [Int: Int]) -> [Replacement] {
        let boundaries = columnChanges.keys.sorted()
        var offset = 0
        var edits: [Replacement] = []
        for (start, end) in zip(boundaries, boundaries.dropFirst()) {
            offset += columnChanges[start, default: 0]
            guard offset != 0 else { continue }
            var cursor = start
            while cursor < end {
                let line = source.lineRange(for: NSRange(location: cursor, length: 0))
                let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
                let leading = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content)
                if leading.length < content.length {
                    edits.append(Replacement(
                        range: NSRange(location: cursor, length: leading.length),
                        replacement: String(repeating: " ", count: max(0, leading.column + offset))
                    ))
                }
                cursor = NSMaxRange(line)
            }
        }
        return edits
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
                    stack[topIndex] = OpenRun(
                        indent: item.indent,
                        separator: item.separator,
                        quoteDepth: item.quoteDepth,
                        items: [item]
                    )
                }
            } else {
                stack.append(OpenRun(
                    indent: item.indent,
                    separator: item.separator,
                    quoteDepth: item.quoteDepth,
                    items: [item]
                ))
            }
        }

        for block in MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks) {
            // Code behind the marker of an item does not end the list.
            if block.startsWithinLine(of: text) { continue }
            switch block.kind {
            case .orderedListItem, .taskListItem(_, isOrdered: true):
                guard let item = orderedItem(block, in: text) else {
                    closeRuns(deeperThanOrEqualTo: leadingWhitespaceLength(at: block.sourceRange.location, in: text))
                    continue
                }
                append(item)
            case .quote:
                let indent = leadingWhitespaceLength(at: block.sourceRange.location, in: text)
                // A quote at a list's own level ends that list even when the
                // quote opens its own numbered run. An indented quote may
                // continue the preceding item and leave its parent run open.
                if let boundary = stack.first(where: { $0.quoteDepth == 0 && $0.indent >= indent }) {
                    closeRuns(deeperThanOrEqualTo: boundary.indent)
                }
                let run = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: text)
                if run.depth > 0,
                   var item = orderedItem(block, in: text, markerOffset: run.range.length) {
                    item.quoteDepth = run.depth
                    append(item)
                } else {
                    closeRuns(deeperThanOrEqualTo: indent)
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

    /// `markerOffset` skips a leading prefix (a blockquote marker run) before
    /// matching the ordered marker; the offset counts toward `indent` so
    /// quote depth participates in run nesting like indentation does.
    private static func orderedItem(_ block: MarkdownBlock, in text: NSString, markerOffset: Int = 0) -> Item? {
        let lineRange = block.sourceRange
        guard lineRange.location >= 0, NSMaxRange(lineRange) <= text.length,
              markerOffset <= lineRange.length else { return nil }
        let scanRange = NSRange(location: lineRange.location + markerOffset, length: lineRange.length - markerOffset)
        guard let marker = MarkdownListMarkerGeometry(in: text, line: scanRange),
              let numberRange = marker.numberRange,
              let number = Int(text.substring(with: numberRange)) else { return nil }
        return Item(
            indent: markerOffset + marker.leadingLength,
            separator: marker.delimiter == 0x29 ? ")" : ".",
            number: number,
            numberRange: numberRange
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
        var shift = 0
        for replacement in replacements {
            let range = replacement.range
            guard caret >= range.location else { break }
            let newLength = replacement.replacement.utf16.count
            if caret < NSMaxRange(range) {
                return range.location + shift + min(caret - range.location, newLength)
            }
            shift += newLength - range.length
        }
        return caret + shift
    }
}
