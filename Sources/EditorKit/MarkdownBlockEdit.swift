import Foundation
import MarkdownCore

public struct MarkdownBlockEdit: Equatable {
    public let replacementRange: NSRange
    public let replacementString: String
    public let selectedRangeAfterEdit: NSRange
    /// Original physical row indices when an edit rebuilds a pipe table.
    let tableRowOrigins: [Int?]?
    /// From edited UTF-16 line starts to original starts for line reordering.
    let sourceLineOrigins: [Int: Int]

    public init(replacementRange: NSRange, replacementString: String, selectedRangeAfterEdit: NSRange) {
        self.init(
            replacementRange: replacementRange,
            replacementString: replacementString,
            selectedRangeAfterEdit: selectedRangeAfterEdit,
            tableRowOrigins: nil
        )
    }

    init(
        replacementRange: NSRange,
        replacementString: String,
        selectedRangeAfterEdit: NSRange,
        tableRowOrigins: [Int?]? = nil,
        sourceLineOrigins: [Int: Int] = [:]
    ) {
        self.replacementRange = replacementRange
        self.replacementString = replacementString
        self.selectedRangeAfterEdit = selectedRangeAfterEdit
        self.tableRowOrigins = tableRowOrigins
        self.sourceLineOrigins = sourceLineOrigins
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.replacementRange == rhs.replacementRange && lhs.replacementString == rhs.replacementString
            && lhs.selectedRangeAfterEdit == rhs.selectedRangeAfterEdit
    }
}

public enum MarkdownBlockIndentationDirection {
    case indent
    case outdent
}

public enum MarkdownBlockEditor {
    public static func thematicBreakEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        if selectedRange.length > 0 {
            let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
            let selectedText = source.substring(with: affectedRange)
            let newline = inferredNewline(
                in: source,
                lineRange: affectedRange,
                insertionLocation: selectedRange.location
            )
            let replacement = "---" + (hasTrailingLineEnding(selectedText) ? newline : "")

            return MarkdownBlockEdit(
                replacementRange: affectedRange,
                replacementString: replacement,
                selectedRangeAfterEdit: NSRange(
                    location: affectedRange.location + (replacement as NSString).length,
                    length: 0
                )
            )
        }

        let newline = lineEndingBeforeInsertion(in: source, insertionLocation: selectedRange.location) ?? "\n"
        let needsLeadingNewline = selectedRange.location > 0 && !isAtLineStart(
            in: source,
            location: selectedRange.location
        )
        let replacement = (needsLeadingNewline ? newline : "") + "---" + newline

        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    /// Post-edit selection for a per-line block edit (list / blockquote /
    /// heading / indentation toggle). The selection start shifts by
    /// `selectionShift` (the first line's prefix change), clamped into
    /// `affectedRange`; the end shifts by the total `delta` across all affected
    /// lines. The length must therefore be measured between the shifted start and
    /// end — deriving it from `delta` alone double-counts the start shift and
    /// over-extends the selection past where it should end (out of bounds for a
    /// whole-buffer selection, which makes the structured-edit apply path reject
    /// and silently drop the entire edit).
    public static func blockEditSelection(
        selectedRange: NSRange,
        affectedRange: NSRange,
        selectionShift: Int,
        delta: Int
    ) -> NSRange {
        let newStart = max(affectedRange.location, selectedRange.location + selectionShift)
        let newEnd = selectedRange.location + selectedRange.length + delta
        let length = selectedRange.length == 0 ? 0 : max(0, newEnd - newStart)
        return NSRange(location: newStart, length: length)
    }

    public static func headingEdit(text: String, selectedRange: NSRange, level: Int) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard (0...6).contains(level),
              isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let contentRange = lineContentRange(in: source, lineRange: lineRange)
        let line = source.substring(with: contentRange)
        let parsedHeading = MarkdownBlockMarkerParser.headingMarker(in: line)
        let content = parsedHeading.map { source.substring(with: NSRange(
            location: contentRange.location + $0.contentRange.location,
            length: $0.contentRange.length
        )) } ?? line
        var replacement = level == 0 ? content : String(repeating: "#", count: level) + " " + content
        var replacementRange = contentRange
        if parsedHeading == nil, !content.trimmingCharacters(in: .whitespaces).isEmpty {
            consumeSetextUnderline(
                in: source,
                lineRange: lineRange,
                contentRange: contentRange,
                replacementRange: &replacementRange,
                replacement: &replacement
            )
        }
        let delta = (replacement as NSString).length - replacementRange.length
        let selectionShift = headingSelectionShift(
            line: line,
            selectedRange: selectedRange,
            contentRange: contentRange,
            level: level
        )

        return MarkdownBlockEdit(
            replacementRange: replacementRange,
            replacementString: replacement,
            selectedRangeAfterEdit: blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: contentRange,
                selectionShift: selectionShift,
                delta: delta
            )
        )
    }

    public static func returnEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let currentLine = source.substring(with: lineContentRange(in: source, lineRange: lineRange))

        guard selectedRange.length == 0 else {
            if MarkdownBlockEditor.isInsideOpenFence(source: source, before: selectedRange.location) {
                guard NSMaxRange(selectedRange) <= NSMaxRange(lineRange) else {
                    return nil
                }

                return fencedCodeContentReturnEdit(
                    source: source,
                    selectedRange: selectedRange,
                    lineRange: lineRange,
                    currentLine: currentLine
                )
            }

            if MarkdownBlockEditor.isInsideOpenMathBlock(source: source, before: selectedRange.location) {
                guard NSMaxRange(selectedRange) <= NSMaxRange(lineRange) else {
                    return nil
                }

                return mathBlockContentReturnEdit(
                    source: source,
                    selectedRange: selectedRange,
                    lineRange: lineRange,
                    currentLine: currentLine
                )
            }

            return nil
        }

        if let fencedCodeExit = fencedCodeExitEdit(
            source: source,
            selectedRange: selectedRange,
            lineRange: lineRange,
            currentLine: currentLine
        ) {
            return fencedCodeExit
        }

        // A non-blank line inside an open code fence is verbatim content: a
        // `- item` / `1. step` / `> quote` there must NOT trigger list or
        // blockquote continuation (which would inject a marker into the code).
        // fencedCodeExitEdit already handled the blank-line / fence-marker cases.
        if MarkdownBlockEditor.isInsideOpenFence(source: source, before: selectedRange.location) {
            return fencedCodeContentReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                currentLine: currentLine
            )
        }

        if let mathBlockExit = mathBlockExitEdit(
            source: source,
            selectedRange: selectedRange,
            lineRange: lineRange,
            currentLine: currentLine
        ) {
            return mathBlockExit
        }

        // Math body is source text, not Markdown structure. A line such as
        // `- x` inside an open display-math block must not become a list item.
        if MarkdownBlockEditor.isInsideOpenMathBlock(source: source, before: selectedRange.location) {
            return mathBlockContentReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                currentLine: currentLine
            )
        }

        return continuationReturnEdit(
            source: source,
            selectedRange: selectedRange,
            lineRange: lineRange,
            currentLine: currentLine
        )
    }

    /// Return as a paragraph break: inserts a blank line (two newlines) so one
    /// press creates a real Markdown paragraph separation, with the caret at the
    /// start of the new paragraph. In the rendered surface a single `\n` is a
    /// soft break that shows as a space, so Enter would otherwise appear to do
    /// nothing; this matches the WYSIWYG expectation that Enter starts a new
    /// paragraph. The caller restricts this to rendered mode and to prose blocks
    /// (paragraph / heading) — lists, blockquotes, code, math, and tables keep
    /// their own Return handling — so it only fires where `returnEdit` returned
    /// nil for a genuine paragraph.
    public static func paragraphBreakReturnEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else { return nil }
        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        // Mid-line, two newlines split the paragraph into two. At an existing
        // line boundary (the caret is already preceded by a break) the paragraph
        // separator already exists, so emit a single newline that grows the run
        // of blank lines by one visible empty line. Always emitting two piled up
        // blank lines that CommonMark collapses, so every Return after the first
        // looked like a no-op.
        let atLineStart: Bool
        if selectedRange.location == 0 {
            atLineStart = true
        } else {
            let previous = source.character(at: selectedRange.location - 1)
            atLineStart = previous == 0x0A || previous == 0x0D
        }
        let replacement = atLineStart ? newline : newline + newline
        // Consume one space/tab after the caret: splitting at a word boundary
        // otherwise leaves the separator as indentation at the new
        // paragraph's head ("# Heading| tail" became "# Heading\n\n tail").
        var consumed = 0
        if selectedRange.length == 0,
           selectedRange.location < NSMaxRange(lineRange),
           selectedRange.location < source.length {
            let next = source.character(at: selectedRange.location)
            if next == 0x20 || next == 0x09 {
                consumed = 1
            }
        }
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: selectedRange.location, length: selectedRange.length + consumed),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    public static func isValidSelectionRange(_ range: NSRange, in source: NSString) -> Bool {
        MarkdownSelectionRangeValidator.isValid(range, in: source)
    }

    private static func headingSelectionShift(
        line: String,
        selectedRange: NSRange,
        contentRange: NSRange,
        level: Int
    ) -> Int {
        let oldPrefixLength = MarkdownBlockMarkerParser.headingMarker(in: line)?.range.length ?? 0
        let newPrefixLength = level == 0 ? 0 : level + 1
        let lineRelativeSelectionLocation = selectedRange.location - contentRange.location

        if lineRelativeSelectionLocation >= oldPrefixLength {
            return newPrefixLength - oldPrefixLength
        }

        return 0
    }

    public static func inferredNewline(
        in source: NSString,
        lineRange: NSRange,
        insertionLocation: Int
    ) -> String {
        MarkdownLineEndingInference.inferredNewline(
            in: source,
            lineRange: lineRange,
            insertionLocation: insertionLocation
        )
    }

    public static func lineEndingBeforeInsertion(in source: NSString, insertionLocation: Int) -> String? {
        MarkdownLineEndingInference.lineEndingBeforeInsertion(
            in: source,
            insertionLocation: insertionLocation
        )
    }

    private static func hasTrailingLineEnding(_ text: String) -> Bool {
        MarkdownLineEndingInference.hasTrailingLineEnding(text)
    }

    private static func isAtLineStart(in source: NSString, location: Int) -> Bool {
        guard location > 0 else {
            return true
        }

        let previous = source.substring(with: NSRange(location: location - 1, length: 1))
        return previous == "\n" || previous == "\r"
    }
}
