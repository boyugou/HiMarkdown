import Foundation
import MarkdownCore

public enum MarkdownPairedDelimiterTyping {
    private static let delimiters = [
        "*": "*",
        "_": "_",
        "`": "`",
        "\"": "\"",
        "'": "'",
        "[": "]",
        "(": ")"
    ]

    /// Wraps `selectedText` in an emphasis delimiter, hoisting leading/trailing
    /// spaces and tabs outside the pair so the delimiters stay flanking. Returns
    /// nil when there is no edge whitespace (the plain wrap is already correct) or
    /// when the selection is entirely whitespace (nothing to emphasize), so the
    /// caller falls back to its default wrap.
    private static func emphasisWrapHoistingEdgeWhitespace(
        _ selectedText: String, delimiter: String, closingDelimiter: String,
        selectedRange: NSRange, delimiterLength: Int
    ) -> MarkdownInlineEdit? {
        let lead = selectedText.prefix { $0 == " " || $0 == "\t" }
        let trail = String(selectedText.reversed().prefix { $0 == " " || $0 == "\t" }.reversed())
        guard lead.count + trail.count > 0 else { return nil }
        let coreStart = selectedText.index(selectedText.startIndex, offsetBy: lead.count)
        let coreEnd = selectedText.index(selectedText.endIndex, offsetBy: -trail.count)
        guard coreStart < coreEnd else { return nil }
        let core = String(selectedText[coreStart..<coreEnd])
        let leadLength = (String(lead) as NSString).length
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: String(lead) + delimiter + core + closingDelimiter + trail,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + leadLength + delimiterLength,
                length: (core as NSString).length
            )
        )
    }

    public static func edit(text: String, selectedRange: NSRange, delimiter: String) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        guard let range = Range(selectedRange, in: text) else {
            return nil
        }

        let delimiterLength = (delimiter as NSString).length
        let selectedText = String(text[range])
        guard !selectedText.contains(where: { $0.isNewline }) else {
            return nil
        }

        if let closingDelimiter = closingDelimiterToSkip(for: delimiter) {
            guard selectedRange.length == 0,
                  selectedRange.location + delimiterLength <= source.length,
                  source.substring(with: NSRange(location: selectedRange.location, length: delimiterLength)) == closingDelimiter else {
                return nil
            }

            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + delimiterLength,
                    length: 0
                )
            )
        }

        guard !isMarkdownFenceTypingContext(delimiter: delimiter, source: source, selectedRange: selectedRange) else {
            return nil
        }

        guard !isInsideFencedCodeBlock(delimiter: delimiter, source: source, selectedRange: selectedRange) else {
            return nil
        }

        guard let closingDelimiter = delimiters[delimiter] else {
            return nil
        }

        if selectedRange.length > 0 {
            // Emphasis delimiters (`*`/`_`) are flanking: leading/trailing
            // whitespace inside the wrap makes them non-flanking so they render
            // literally (`*word *`). Hoist that whitespace outside the pair. Code,
            // quote, and bracket pairs keep an interior space as valid content.
            if delimiter == "*" || delimiter == "_",
               let hoisted = emphasisWrapHoistingEdgeWhitespace(
                selectedText, delimiter: delimiter, closingDelimiter: closingDelimiter,
                selectedRange: selectedRange, delimiterLength: delimiterLength) {
                return hoisted
            }
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: delimiter + selectedText + closingDelimiter,
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + delimiterLength,
                    length: selectedRange.length
                )
            )
        }

        guard shouldPairTypedDelimiter(delimiter, in: text, selectedRange: selectedRange) else {
            return nil
        }

        // Skip past an identical next character only for SYMMETRIC delimiters
        // (closing == opening, e.g. `*`, `` ` ``, `"`): typing the second copy of
        // something already present should glide over it. An asymmetric opener
        // (`[`, `(`) has no such "type the closing copy" semantics — typing it
        // before an existing `[`/`(` must insert a new pair, not silently drop
        // the keystroke and advance the caret.
        if closingDelimiter == delimiter,
           selectedRange.location + delimiterLength <= source.length,
           source.substring(with: NSRange(location: selectedRange.location, length: delimiterLength)) == delimiter {
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + delimiterLength,
                    length: 0
                )
            )
        }

        if delimiter == "`", hasUnclosedLeadingCodeRun(in: text[..<range.lowerBound]) {
            return nil
        }

        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: delimiter + closingDelimiter,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + delimiterLength,
                length: 0
            )
        )
    }

    /// At line start we insert backticks literally so the user can type a fence.
    /// If the line becomes inline code, its closing run must also be typed
    /// literally. A shorter run inside double-backtick code is content.
    private static func hasUnclosedLeadingCodeRun(in prefix: Substring) -> Bool {
        let lineStart = prefix.lastIndex(where: \.isNewline).map { prefix.index(after: $0) } ?? prefix.startIndex
        let line = prefix[lineStart...].drop { $0 == " " || $0 == "\t" }
        let opener = line.prefix { $0 == "`" }
        guard !opener.isEmpty, opener.count <= 2 else { return false }

        var rest = line[opener.endIndex...]
        while let start = rest.firstIndex(of: "`") {
            let run = rest[start...].prefix { $0 == "`" }
            if run.count == opener.count { return false }
            rest = rest[run.endIndex...]
        }
        return true
    }

    private static func isMarkdownFenceTypingContext(
        delimiter: String,
        source: NSString,
        selectedRange: NSRange
    ) -> Bool {
        guard delimiter == "`",
              selectedRange.length == 0,
              selectedRange.location <= source.length else {
            return false
        }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = source.substring(with: lineContentRange(in: source, lineRange: lineRange))
        return line.allSatisfy { character in
            character == " " || character == "\t" || character == "`"
        }
    }

    private static func isInsideFencedCodeBlock(
        delimiter: String,
        source: NSString,
        selectedRange: NSRange
    ) -> Bool {
        guard delimiter == "`",
              selectedRange.length == 0,
              selectedRange.location <= source.length else {
            return false
        }

        let currentLineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        var location = 0
        var openFence: MarkdownFenceMarker?
        while location < currentLineRange.location {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let line = source.substring(with: lineContentRange(in: source, lineRange: lineRange))
            if let fence = MarkdownFenceMarkerParser.marker(in: line) {
                if openFence == nil {
                    openFence = fence
                } else if fence.closes(openFence) {
                    openFence = nil
                }
            }

            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }

        return openFence != nil
    }

    private static func lineContentRange(in source: NSString, lineRange: NSRange) -> NSRange {
        var length = lineRange.length
        while length > 0 {
            let character = source.character(at: lineRange.location + length - 1)
            if character == 10 || character == 13 {
                length -= 1
            } else {
                break
            }
        }

        return NSRange(location: lineRange.location, length: length)
    }

    private static func shouldPairTypedDelimiter(
        _ delimiter: String,
        in text: String,
        selectedRange: NSRange
    ) -> Bool {
        guard delimiter == "_" || delimiter == "'" else {
            return true
        }

        // `_` and `'` double as word characters (snake_case, don't, Bob's), so a
        // pair opens only when neither neighbor belongs to a word.
        return !isWordLikeCharacter(before: selectedRange.location, in: text) &&
            !isWordLikeCharacter(at: selectedRange.location, in: text)
    }

    private static func closingDelimiterToSkip(for delimiter: String) -> String? {
        delimiters.first { $0.value == delimiter && $0.key != delimiter }?.value
    }

    private static func isWordLikeCharacter(before location: Int, in text: String) -> Bool {
        guard location > 0 else {
            return false
        }

        return isWordLikeCharacter(at: location - 1, in: text)
    }

    private static func isWordLikeCharacter(at location: Int, in text: String) -> Bool {
        let source = text as NSString
        guard location >= 0, location < source.length else {
            return false
        }

        let unit = source.character(at: location)
        if unit == 95 { return true }
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }
}
