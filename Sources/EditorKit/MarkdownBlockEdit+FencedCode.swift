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

    /// Replaces the language token on a fenced-code opening line, preserving
    /// the fence, spacing, and any options. Clearing a language leaves `text`
    /// when options follow, so the first option cannot become the language.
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
        guard let token = CodeFenceLanguageCompletion.languageToken(
            in: source,
            at: openingFenceLineLocation,
            allowingQuote: true
        ) else { return nil }
        let tokenEnd = NSMaxRange(token.range)
        let options = source.substring(with: NSRange(location: tokenEnd, length: NSMaxRange(token.line) - tokenEnd))
        let trimmedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement = trimmedLanguage.isEmpty && options.contains(where: { !$0.isWhitespace })
            ? CodeFenceLanguageCompletion.explicitPlainTextLanguage
            : trimmedLanguage
        guard replacement != source.substring(with: token.range) else { return nil }
        return MarkdownBlockEdit(
            replacementRange: token.range,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: token.range.location + replacement.utf16.count, length: 0)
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
        let itemFence = MarkdownCodeFence(startingItemOn: openingLineRange, in: source)
        guard itemFence != nil || MarkdownBlockMarkerParser.isFenceLine(openingLine) else {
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

        // The code of a list item becomes the text behind its marker.
        let start = itemFence?.location ?? openingLineRange.location
        var kept = selectedRange
        if let itemFence {
            let indentation = MarkdownListMarkerGeometry.leadingLength(
                in: source, line: selectedRange, column: itemFence.itemColumn
            )
            kept = NSRange(location: kept.location + indentation, length: kept.length - indentation)
        }
        // Without its line break in the selection, the code would run into the text below the block.
        let last = source.character(at: selectedEnd - 1)
        let end = last == 0x0A || last == 0x0D
            ? NSMaxRange(closingLineRange)
            : NSMaxRange(lineContentRange(in: source, lineRange: closingLineRange))
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: start, length: end - start),
            replacementString: source.substring(with: kept),
            selectedRangeAfterEdit: NSRange(location: start, length: kept.length)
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
