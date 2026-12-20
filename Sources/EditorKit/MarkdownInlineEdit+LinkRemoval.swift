import Foundation
import MarkdownCore

public extension MarkdownInlineEditor {
    static func editByRemovingLinkLikeMarkup(
        text: String,
        selectedRange: NSRange,
        selectedText: String,
        prefix: String
    ) -> MarkdownInlineEdit? {
        if selectedRange.length == 0 {
            return editByRemovingLinkLikeMarkupAroundInsertionPoint(
                text: text,
                selectedRange: selectedRange,
                prefix: prefix
            )
        }

        let source = text as NSString
        let prefixLength = prefix.utf16.count
        let openingBracketLocation = selectedRange.location - 1
        let replacementLocation = openingBracketLocation - prefixLength
        let closingBracketLocation = selectedRange.location + selectedRange.length

        guard selectedRange.length > 0,
              openingBracketLocation >= 0,
              replacementLocation >= 0,
              !MarkdownInlineEscaping.isEscaped(location: replacementLocation, in: text),
              closingBracketLocation + 2 <= source.length,
              source.substring(with: NSRange(location: openingBracketLocation, length: 1)) == "[",
              source.substring(with: NSRange(location: closingBracketLocation, length: 2)) == "](" else {
            return nil
        }

        if prefixLength > 0 {
            guard source.substring(with: NSRange(location: replacementLocation, length: prefixLength)) == prefix else {
                return nil
            }
        } else {
            guard openingBracketLocation == 0 ||
                source.substring(with: NSRange(location: openingBracketLocation - 1, length: 1)) != "!" else {
                return nil
            }
        }

        let destinationStart = closingBracketLocation + 2
        guard let closingParenLocation = closingParenthesisLocation(from: destinationStart, in: source, text: text)
        else {
            return nil
        }

        return MarkdownInlineEdit(
            replacementRange: NSRange(
                location: replacementLocation,
                length: closingParenLocation + 1 - replacementLocation
            ),
            replacementString: selectedText,
            selectedRangeAfterEdit: NSRange(location: replacementLocation, length: selectedRange.length)
        )
    }

    static func editByRemovingLinkLikeMarkupAroundInsertionPoint(
        text: String,
        selectedRange: NSRange,
        prefix: String
    ) -> MarkdownInlineEdit? {
        let source = text as NSString
        let openingMarkup = "\(prefix)["
        let openingLength = openingMarkup.utf16.count
        var searchEnd = min(selectedRange.location, source.length)

        while searchEnd >= openingLength {
            let openingSearchRange = NSRange(location: 0, length: searchEnd)
            let openingRange = source.range(of: openingMarkup, options: .backwards, range: openingSearchRange)

            guard openingRange.location != NSNotFound else {
                return nil
            }

            guard !MarkdownInlineEscaping.isEscaped(location: openingRange.location, in: text) else {
                searchEnd = openingRange.location
                continue
            }

            if prefix.isEmpty,
               openingRange.location > 0,
               source.substring(with: NSRange(location: openingRange.location - 1, length: 1)) == "!" {
                searchEnd = openingRange.location
                continue
            }

            let textStart = openingRange.location + openingLength
            guard selectedRange.location >= textStart,
                  let closingBracketLocation = closingBracketLocation(from: textStart, in: source, text: text),
                  selectedRange.location <= closingBracketLocation,
                  closingBracketLocation + 1 < source.length,
                  source.substring(with: NSRange(location: closingBracketLocation + 1, length: 1)) == "(",
                  let closingParenLocation = closingParenthesisLocation(
                      from: closingBracketLocation + 2,
                      in: source,
                      text: text
                  ) else {
                searchEnd = openingRange.location
                continue
            }

            let contentRange = NSRange(location: textStart, length: closingBracketLocation - textStart)
            let content = source.substring(with: contentRange)
            return MarkdownInlineEdit(
                replacementRange: NSRange(
                    location: openingRange.location,
                    length: closingParenLocation + 1 - openingRange.location
                ),
                replacementString: content,
                selectedRangeAfterEdit: NSRange(location: selectedRange.location - openingLength, length: 0)
            )
        }

        return nil
    }
}
