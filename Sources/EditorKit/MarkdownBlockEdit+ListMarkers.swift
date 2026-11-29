import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func orderedListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedText = source.substring(with: affectedRange)
        let lines = splitLinesPreservingEndings(affectedText)
        guard !lines.isEmpty else {
            return nil
        }

        let shouldRemove = lines.allSatisfy { line in
            isBlankLine(line) || MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: line) != nil
        }
        var nextNumber = 1
        let replacement = lines
            .map { line -> String in
                if shouldRemove { return removeOrderedListPrefix(from: line) }
                // ADD marks only unmarked, non-blank lines — a mixed
                // selection must not double-mark the already-listed ones.
                if isBlankLine(line) || MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: line) != nil {
                    return line
                }
                defer { nextNumber += 1 }
                return "\(nextNumber). " + line
            }
            .joined()
        let delta = (replacement as NSString).length - affectedRange.length
        let selectionShift = shouldRemove ? -firstOrderedListPrefixLength(in: lines)
            : firstLineInsertionShift(in: lines, markerLength: 3) { MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: $0) != nil }

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: affectedRange,
                selectionShift: selectionShift,
                delta: delta
            )
        )
    }

    static func unorderedListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedText = source.substring(with: affectedRange)
        let lines = splitLinesPreservingEndings(affectedText)
        guard !lines.isEmpty else {
            return nil
        }

        let shouldRemove = lines.allSatisfy { line in
            isBlankLine(line) || MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: line) != nil
        }
        let replacement = lines
            .map { line -> String in
                if shouldRemove { return removeUnorderedListPrefix(from: line) }
                if isBlankLine(line) || MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: line) != nil {
                    return line
                }
                return "- " + line
            }
            .joined()
        let delta = (replacement as NSString).length - affectedRange.length
        let selectionShift = shouldRemove ? -firstUnorderedListPrefixLength(in: lines)
            : firstLineInsertionShift(in: lines, markerLength: 2) { MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: $0) != nil }

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: affectedRange,
                selectionShift: selectionShift,
                delta: delta
            )
        )
    }

    static func taskListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedText = source.substring(with: affectedRange)
        let lines = splitLinesPreservingEndings(affectedText)
        guard !lines.isEmpty else {
            return nil
        }

        let shouldRemove = lines.allSatisfy { line in
            isBlankLine(line) || MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: line) != nil
        }
        let replacement = lines
            .map { line -> String in
                if shouldRemove { return removeTaskListPrefix(from: line) }
                if isBlankLine(line) || MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: line) != nil {
                    return line
                }
                return taskListLine(from: line)
            }
            .joined()
        let delta = (replacement as NSString).length - affectedRange.length
        let selectionShift = shouldRemove ? -firstTaskListPrefixLength(in: lines) : firstTaskListInsertionShift(in: lines)

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: affectedRange,
                selectionShift: selectionShift,
                delta: delta
            )
        )
    }

    static func blockquoteEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedText = source.substring(with: affectedRange)
        let lines = splitLinesPreservingEndings(affectedText)
        guard !lines.isEmpty else {
            return nil
        }

        let shouldRemove = lines.allSatisfy { line in
            isBlankLine(line) || MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) != nil
        }
        let replacement = lines
            .map { line -> String in
                if shouldRemove { return removeBlockquotePrefix(from: line) }
                if isBlankLine(line) || MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) != nil {
                    return line
                }
                return "> " + line
            }
            .joined()
        let delta = (replacement as NSString).length - affectedRange.length
        let selectionShift = shouldRemove ? -firstBlockquotePrefixLength(in: lines)
            : firstLineInsertionShift(in: lines, markerLength: 2) { MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: $0) != nil }

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: affectedRange,
                selectionShift: selectionShift,
                delta: delta
            )
        )
    }

    private static func firstBlockquotePrefixLength(in lines: [String]) -> Int {
        lines.compactMap { MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: $0) }.first ?? 0
    }

    private static func firstUnorderedListPrefixLength(in lines: [String]) -> Int {
        lines.compactMap { MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: $0) }.first ?? 0
    }

    private static func firstTaskListPrefixLength(in lines: [String]) -> Int {
        lines.compactMap { MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: $0) }.first ?? 0
    }

    /// The add-mode caret shift for the first affected line: 0 when that line is
    /// blank or already carries the marker (it is left unchanged by the map, so
    /// the caret must not move), otherwise the inserted marker's length. Mirrors
    /// `firstTaskListInsertionShift`, which the task-list path already uses.
    private static func firstLineInsertionShift(in lines: [String], markerLength: Int, isMarked: (String) -> Bool) -> Int {
        guard let first = lines.first else { return 0 }
        return (isBlankLine(first) || isMarked(first)) ? 0 : markerLength
    }

    private static func firstTaskListInsertionShift(in lines: [String]) -> Int {
        guard let first = lines.first else { return 0 }
        // An already-checked line is left untouched, so the caret does not shift;
        // the checkbox `[ ] ` (4) is inserted after an existing bullet marker;
        // a line with no bullet gets a full `- [ ] ` (6) after its indentation.
        if MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: first) != nil { return 0 }
        return MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: first) != nil ? 4 : 6
    }

    private static func firstOrderedListPrefixLength(in lines: [String]) -> Int {
        lines.compactMap { MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: $0) }.first ?? 0
    }

    private static func removeOrderedListPrefix(from line: String) -> String {
        guard let length = MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: line) else {
            return line
        }

        return String(line.dropFirst(length))
    }

    private static func removeUnorderedListPrefix(from line: String) -> String {
        guard let length = MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: line) else {
            return line
        }

        return String(line.dropFirst(length))
    }

    private static func removeTaskListPrefix(from line: String) -> String {
        guard let length = MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: line) else {
            return line
        }

        return String(line.dropFirst(length))
    }

    private static func taskListLine(from line: String) -> String {
        // A line that is already a task item is left unchanged. This matters for a
        // mixed multi-line selection (some lines already tasks, some not): the
        // edit toggles task markers on, and re-marking an existing task would
        // otherwise insert a second checkbox after its bullet (`- [ ] [ ] x`).
        if MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: line) != nil {
            return line
        }

        if let listPrefixLength = MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: line) {
            // Insert the checkbox after the existing bullet marker, preserving
            // any leading indentation (the bullet prefix can carry up to three
            // leading spaces/tabs) so a nested bullet stays nested.
            let prefix = line.prefix(listPrefixLength)
            return prefix + "[ ] " + line.dropFirst(listPrefixLength)
        }

        // No bullet: a full task marker, placed after the line's own leading
        // indentation rather than before it.
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        return indent + "- [ ] " + line.dropFirst(indent.count)
    }

    private static func removeBlockquotePrefix(from line: String) -> String {
        guard let length = MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) else {
            return line
        }

        return String(line.dropFirst(length))
    }
}


private func isBlankLine(_ line: String) -> Bool {
    line.allSatisfy { $0 == " " || $0 == "\t" || $0.isNewline }
}
