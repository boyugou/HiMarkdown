import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func fencedCodeEdit(
        text: String,
        selectedRange: NSRange,
        defaultLanguage: String = CodeFenceLanguageCompletion.defaultLanguage
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        if let unwrappedEdit = editByRemovingFencedCodeBlock(source: source, selectedRange: selectedRange) {
            return unwrappedEdit
        }

        let language = CodeFenceLanguageCompletion.sanitized(defaultLanguage)
        let openingFence = language.isEmpty ? "```" : "```\(language)"

        if selectedRange.length == 0 {
            let newline = lineEndingBeforeInsertion(in: source, insertionLocation: selectedRange.location) ?? "\n"
            let prefix = selectedRange.location == 0 ? "" : newline
            let replacement = "\(prefix)\(openingFence)\(newline)\(newline)```"
            let cursorLocation = selectedRange.location
                + (prefix as NSString).length
                + (openingFence as NSString).length
                + (newline as NSString).length

            return MarkdownBlockEdit(
                replacementRange: selectedRange,
                replacementString: replacement,
                selectedRangeAfterEdit: NSRange(location: cursorLocation, length: 0)
            )
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let selectedText = source.substring(with: affectedRange)
        let newline = inferredNewline(in: source, lineRange: affectedRange, insertionLocation: selectedRange.location)
        let content = MarkdownLineEndingInference.removingTrailingLineEnding(from: selectedText)
        let replacement = "\(openingFence)\(newline)\(content)\(newline)```"

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: affectedRange.location + (openingFence as NSString).length + (newline as NSString).length,
                length: (content as NSString).length
            )
        )
    }

    /// Rewrites the info string (language) of the fenced-code opening line that
    /// contains `openingFenceLineLocation`, preserving the leading indent and the
    /// fence run (``` or ~~~). The whole info string is replaced with `language`
    /// (trimmed; the syntax highlighter only reads the first token anyway), so an
    /// empty `language` clears it. Returns nil if that line is not a fence line.
    ///
    /// This is the source-edit core of the rendered-view language picker: a click
    /// on the code block's language label resolves the opening fence line and
    /// calls this; selecting a language applies the returned edit.
    static func setFencedCodeLanguageEdit(
        text: String,
        openingFenceLineLocation: Int,
        language: String
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard openingFenceLineLocation >= 0, openingFenceLineLocation <= source.length else {
            return nil
        }
        let lineRange = source.lineRange(for: NSRange(location: openingFenceLineLocation, length: 0))
        let contentRange = lineContentRange(in: source, lineRange: lineRange)
        let line = source.substring(with: contentRange)
        guard let marker = MarkdownFenceMarkerParser.marker(in: line) else {
            return nil
        }

        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let trimmedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines)
        let newLine = "\(indent)\(marker.text)\(trimmedLanguage)"
        guard newLine != line else {
            return nil
        }
        return MarkdownBlockEdit(
            replacementRange: contentRange,
            replacementString: newLine,
            selectedRangeAfterEdit: NSRange(location: contentRange.location + (newLine as NSString).length, length: 0)
        )
    }

    private static func editByRemovingFencedCodeBlock(
        source: NSString,
        selectedRange: NSRange
    ) -> MarkdownBlockEdit? {
        guard selectedRange.length > 0 else {
            return nil
        }

        let openingLineRange = source.lineRange(for: NSRange(location: max(0, selectedRange.location - 1), length: 0))
        let openingLine = source.substring(with: lineContentRange(in: source, lineRange: openingLineRange))
        guard MarkdownBlockMarkerParser.isFenceLine(openingLine) else {
            return nil
        }

        let selectedEnd = selectedRange.location + selectedRange.length
        guard let closingLineLocation = lineLocationAfterSelection(in: source, selectedEnd: selectedEnd) else {
            return nil
        }

        let closingLineRange = source.lineRange(for: NSRange(location: closingLineLocation, length: 0))
        let closingLine = source.substring(with: lineContentRange(in: source, lineRange: closingLineRange))
        guard MarkdownBlockMarkerParser.isFenceLine(closingLine) else {
            return nil
        }

        let replacementRange = NSRange(
            location: openingLineRange.location,
            length: closingLineRange.location + closingLineRange.length - openingLineRange.location
        )
        let content = source.substring(with: selectedRange)

        return MarkdownBlockEdit(
            replacementRange: replacementRange,
            replacementString: content,
            selectedRangeAfterEdit: NSRange(location: openingLineRange.location, length: selectedRange.length)
        )
    }

    private static func lineLocationAfterSelection(in source: NSString, selectedEnd: Int) -> Int? {
        guard selectedEnd < source.length else {
            return nil
        }

        let character = source.substring(with: NSRange(location: selectedEnd, length: 1))
        if character == "\r" {
            let nextLocation = selectedEnd + 1
            if nextLocation < source.length,
               source.substring(with: NSRange(location: nextLocation, length: 1)) == "\n" {
                return nextLocation + 1 < source.length ? nextLocation + 1 : nil
            }
            return nextLocation < source.length ? nextLocation : nil
        }

        if character == "\n" {
            let nextLocation = selectedEnd + 1
            return nextLocation < source.length ? nextLocation : nil
        }

        return selectedEnd
    }

}
