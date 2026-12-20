import Foundation
import MarkdownCore

public extension MarkdownInlineEditor {
    static func editByRemovingDelimitersInsideSelection(
        text: String,
        selectedRange: NSRange,
        selectedText: String,
        delimiter: String,
        delimiterLength: Int
    ) -> MarkdownInlineEdit? {
        let selected = selectedText as NSString
        guard selected.length > 2 * delimiterLength,
              selected.substring(to: delimiterLength) == delimiter,
              selected.substring(from: selected.length - delimiterLength) == delimiter else {
            return nil
        }
        // An escaped boundary delimiter (`\*`) is a literal character, not real
        // emphasis markup; stripping it would drop the escape and corrupt the
        // source. The closing delimiter sits one delimiter-length before the
        // selection's end.
        let closingLocation = NSMaxRange(selectedRange) - delimiterLength
        guard !MarkdownInlineEscaping.isEscaped(location: selectedRange.location, in: text),
              !MarkdownInlineEscaping.isEscaped(location: closingLocation, in: text) else {
            return nil
        }
        let innerRange = NSRange(location: delimiterLength, length: selected.length - 2 * delimiterLength)
        let inner = selected.substring(with: innerRange)
        guard inner.first.map({ String($0) != delimiterCharacter(delimiter) }) ?? false,
              inner.last.map({ String($0) != delimiterCharacter(delimiter) }) ?? false else {
            return nil
        }
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: inner,
            selectedRangeAfterEdit: NSRange(location: selectedRange.location, length: (inner as NSString).length)
        )
    }

    static func editByRemovingDelimitersAroundSelection(
        text: String,
        selectedRange: NSRange,
        selectedText: String,
        delimiter: String,
        delimiterLength: Int
    ) -> MarkdownInlineEdit? {
        let source = text as NSString
        let openingLocation = selectedRange.location - delimiterLength
        let closingLocation = selectedRange.location + selectedRange.length
        guard openingLocation >= 0,
              closingLocation + delimiterLength <= source.length,
              !MarkdownInlineEscaping.isEscaped(location: openingLocation, in: text),
              !MarkdownInlineEscaping.isEscaped(location: closingLocation, in: text),
              source.substring(with: NSRange(location: openingLocation, length: delimiterLength)) == delimiter,
              source.substring(with: NSRange(location: closingLocation, length: delimiterLength)) == delimiter,
              isStandaloneDelimiter(
                  in: source,
                  range: NSRange(location: openingLocation, length: delimiterLength),
                  delimiter: delimiter
              ),
              isStandaloneDelimiter(
                  in: source,
                  range: NSRange(location: closingLocation, length: delimiterLength),
                  delimiter: delimiter
              ) else {
            return nil
        }
        return MarkdownInlineEdit(
            replacementRange: NSRange(
                location: openingLocation,
                length: selectedRange.length + delimiterLength * 2
            ),
            replacementString: selectedText,
            selectedRangeAfterEdit: NSRange(location: openingLocation, length: selectedRange.length)
        )
    }

    static func editByRemovingDelimitersAroundInsertionPoint(
        text: String,
        selectedRange: NSRange,
        delimiter: String,
        delimiterLength: Int
    ) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard let delimitedRange = innermostDelimitedRange(
            in: source,
            containing: selectedRange.location,
            delimiter: delimiter,
            delimiterLength: delimiterLength
        ) else {
            return nil
        }
        let contentRange = NSRange(
            location: delimitedRange.location + delimiterLength,
            length: delimitedRange.length - delimiterLength * 2
        )
        let content = source.substring(with: contentRange)
        let selectionLocation = selectedRange.location - delimiterLength
        return MarkdownInlineEdit(
            replacementRange: delimitedRange,
            replacementString: content,
            selectedRangeAfterEdit: NSRange(location: selectionLocation, length: 0)
        )
    }

    static func innermostDelimitedRange(
        in source: NSString,
        containing location: Int,
        delimiter: String,
        delimiterLength: Int
    ) -> NSRange? {
        guard source.length >= delimiterLength * 2 else {
            return nil
        }

        let text = source as String
        var searchEnd = min(location, source.length)
        while searchEnd >= delimiterLength {
            let openingSearchRange = NSRange(location: 0, length: searchEnd)
            let openingRange = source.range(of: delimiter, options: .backwards, range: openingSearchRange)

            guard openingRange.location != NSNotFound else {
                return nil
            }
            guard isStandaloneDelimiter(in: source, range: openingRange, delimiter: delimiter) else {
                searchEnd = openingRange.location
                continue
            }

            guard !MarkdownInlineEscaping.isEscaped(location: openingRange.location, in: text) else {
                searchEnd = openingRange.location
                continue
            }

            let contentStart = openingRange.location + delimiterLength
            if delimiterFlanks(delimiter), contentStart >= source.length || isWhitespaceCharacter(
                source,
                at: contentStart
            ) {
                searchEnd = openingRange.location
                continue
            }
            guard location >= contentStart else {
                searchEnd = openingRange.location
                continue
            }

            var closingSearchStart = max(location, contentStart)
            while source.length - closingSearchStart >= delimiterLength {
                let closingRange = source.range(
                    of: delimiter,
                    options: [],
                    range: NSRange(location: closingSearchStart, length: source.length - closingSearchStart)
                )

                guard closingRange.location != NSNotFound else {
                    return nil
                }

                guard isStandaloneDelimiter(in: source, range: closingRange, delimiter: delimiter) else {
                    return nil
                }

                // An escaped delimiter (`\*`) is literal content, not a closer;
                // skip it and keep searching so the real closing delimiter is
                // matched instead of corrupting the escaped run.
                if MarkdownInlineEscaping.isEscaped(location: closingRange.location, in: text) {
                    closingSearchStart = closingRange.location + delimiterLength
                    continue
                }

                if delimiterFlanks(delimiter), isWhitespaceCharacter(source, at: closingRange.location - 1) {
                    return nil
                }
                return NSRange(
                    location: openingRange.location,
                    length: closingRange.location + delimiterLength - openingRange.location
                )
            }
            return nil
        }

        return nil
    }
}
