import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownBlockEditor {
    static func orderedListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }
        if let start = blankLineMarkerEdit("1. ", in: source, selection: selectedRange) {
            return start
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
        let selectionShift = shouldRemove
            ? -firstOrderedListPrefixLength(in: lines)
            :
            firstLineInsertionShift(in: lines, markerLength: 3) {
                MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: $0) != nil
            }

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
        if let start = blankLineMarkerEdit("- ", in: source, selection: selectedRange) {
            return start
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
        let selectionShift = shouldRemove
            ? -firstUnorderedListPrefixLength(in: lines)
            :
            firstLineInsertionShift(in: lines, markerLength: 2) {
                MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: $0) != nil
            }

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
        if let start = blankLineMarkerEdit("- [ ] ", in: source, selection: selectedRange) {
            return start
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedText = source.substring(with: affectedRange)
        let lines = splitLinesPreservingEndings(affectedText)
        guard !lines.isEmpty else {
            return nil
        }

        let taskLines = lines.map(TaskListLine.init)
        let shouldRemove = taskLines.allSatisfy { $0.isBlank || $0.task != nil }
        var position = affectedRange.location
        var edits: [MarkdownBlockEdit.SourceReplacement] = []
        var firstLineShift = 0
        for line in taskLines {
            if let edit = line.taskEdit(removeOnly: shouldRemove) {
                if position == affectedRange.location { firstLineShift = edit.text.utf16.count - edit.range.length }
                edits.append(.init(
                    range: NSRange(location: position + edit.range.location, length: edit.range.length),
                    text: edit.text
                ))
            }
            position += line.source.length
        }
        guard let edit = MarkdownBlockEdit.replacing(edits, in: source, preserving: selectedRange) else { return nil }
        let before = NSRange(
            location: affectedRange.location,
            length: edit.replacementRange.location - affectedRange.location
        )
        let afterEdit = NSMaxRange(edit.replacementRange)
        let after = NSRange(location: afterEdit, length: NSMaxRange(affectedRange) - afterEdit)
        let replacement = source.substring(with: before) + edit.replacementString + source.substring(with: after)
        let selection = selectedRange == affectedRange
            ? blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: affectedRange,
                selectionShift: firstLineShift,
                delta: replacement.utf16.count - affectedRange.length
            )
            : edit.selectedRangeAfterEdit
        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: selection
        )
    }

    static func blockquoteEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }
        if let start = blankLineMarkerEdit("> ", in: source, selection: selectedRange) {
            return start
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
        let selectionShift = shouldRemove
            ? -firstBlockquotePrefixLength(in: lines)
            :
            firstLineInsertionShift(in: lines, markerLength: 2) {
                MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: $0) != nil
            }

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

    /// Choosing a list or quote before typing starts it on the caret's empty
    /// line. Directly below a paragraph the marker needs its own line first:
    /// `- ` there would underline the paragraph and turn it into a heading.
    private static func blankLineMarkerEdit(
        _ marker: String, in source: NSString, selection: NSRange
    ) -> MarkdownBlockEdit? {
        guard selection.length == 0 else { return nil }
        let line = source.lineRange(for: selection)
        let content = lineContentRange(in: source, lineRange: line)
        guard isBlankLine(source.substring(with: content)) else { return nil }
        var separator = ""
        if line.location > 0 {
            let previous = source.lineRange(for: NSRange(location: line.location - 1, length: 0))
            let above = source.substring(with: lineContentRange(in: source, lineRange: previous))
            let isMarked = MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: above) != nil
                || MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: above) != nil
                || MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: above) != nil
            if !isBlankLine(above), !isMarked {
                separator = lineEndingBeforeInsertion(in: source, insertionLocation: line.location) ?? "\n"
            }
        }
        let replacement = separator + marker
        return MarkdownBlockEdit(
            replacementRange: content,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: content.location + replacement.utf16.count, length: 0)
        )
    }

    private static func firstBlockquotePrefixLength(in lines: [String]) -> Int {
        lines.compactMap { MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: $0) }.first ?? 0
    }

    private static func firstUnorderedListPrefixLength(in lines: [String]) -> Int {
        lines.compactMap { MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: $0) }.first ?? 0
    }

    /// The add-mode caret shift for the first affected line: 0 when that line is
    /// blank or already carries the marker (it is left unchanged by the map, so
    /// the caret must not move), otherwise the inserted marker's length.
    private static func firstLineInsertionShift(
        in lines: [String],
        markerLength: Int,
        isMarked: (String) -> Bool
    ) -> Int {
        guard let first = lines.first else { return 0 }
        return (isBlankLine(first) || isMarked(first)) ? 0 : markerLength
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

private struct TaskListLine {
    let source: NSString
    let content: NSRange
    let task: MarkdownTaskListMarker?

    init(_ line: String) {
        let source = line as NSString
        self.source = source
        let lineRange = NSRange(location: 0, length: source.length)
        let withoutEnding = MarkdownBlockEditor.lineContentRange(in: source, lineRange: lineRange)
        let innerStart = NSMaxRange(MarkdownBlockquote.markerRun(atLineStart: 0, in: source).range)
        content = NSRange(location: innerStart, length: max(0, NSMaxRange(withoutEnding) - innerStart))
        task = MarkdownTaskListMarker(in: source, line: content)
    }

    var isBlank: Bool { isBlankLine(source.substring(with: content)) }

    func taskEdit(removeOnly: Bool) -> MarkdownBlockEdit.SourceReplacement? {
        if let task {
            guard removeOnly else { return nil }
            // Numbering is independent of completion. Removing a checkbox
            // from an ordered task restores the original numbered item.
            let start = task.list.numberRange == nil ? content.location : task.checkboxRange.location
            let range = NSRange(location: start, length: task.contentRange.location - start)
            return .init(range: range, text: "")
        }
        guard !isBlank, !removeOnly else { return nil }
        if let marker = MarkdownListMarkerGeometry(in: source, line: content) {
            let offset = marker.contentLocation
            let checkbox = marker.hasSeparatingWhitespace ? "[ ] " : " [ ] "
            return .init(range: NSRange(location: offset, length: 0), text: checkbox)
        }
        let indentation = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content).length
        let offset = content.location + indentation
        return .init(range: NSRange(location: offset, length: 0), text: "- [ ] ")
    }
}
