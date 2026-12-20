import Foundation
import MarkdownCore

public enum MarkdownEmptyPairDeletion {
    /// Longest-first so `$$|$$` and `==|==` match before their single-character
    /// or shorter forms. Includes every pair the wrap commands can leave at the
    /// caret (Inline Math `$|$`, Highlight `==|==`), not just typed auto-pairs.
    private static let delimiters = ["$$", "==", "~~", "**", "__", "`", "*", "_", "$"]
    private static let bracketLikePairs = [
        ("[", "]"),
        ("(", ")")
    ]

    /// `protectedSpans` is evaluated only after a literal pair matches. Editors
    /// can supply their current parse cache; ordinary deletion never parses.
    /// Include nested emphasis spans omitted by primary-span containment dedup.
    public static func backwardEdit(
        text: String,
        selectedRange: NSRange,
        protectedSpans: (() -> [MarkdownSpan])? = nil
    ) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              selectedRange.length == 0 else {
            return nil
        }

        if let linkLikeEdit = emptyLinkLikeScaffoldDeletionEdit(
            source: source,
            text: text,
            selectedRange: selectedRange
        ) {
            return linkLikeEdit
        }

        if let bracketPairEdit = emptyBracketLikePairDeletionEdit(
            source: source,
            text: text,
            selectedRange: selectedRange
        ) {
            return bracketPairEdit
        }

        for delimiter in delimiters {
            let delimiterLength = delimiter.utf16.count
            let openingLocation = selectedRange.location - delimiterLength
            let closingLocation = selectedRange.location
            guard openingLocation >= 0,
                  closingLocation + delimiterLength <= source.length else {
                continue
            }

            let openingRange = NSRange(location: openingLocation, length: delimiterLength)
            let closingRange = NSRange(location: closingLocation, length: delimiterLength)
            guard source.substring(with: openingRange) == delimiter,
                  source.substring(with: closingRange) == delimiter,
                  !MarkdownInlineEscaping.isEscaped(location: openingLocation, in: text) else {
                continue
            }

            let replacement = NSRange(location: openingLocation, length: delimiterLength * 2)
            guard !intersectsExistingMarkup(replacement, text: text, protectedSpans: protectedSpans) else { return nil }
            return MarkdownInlineEdit(
                replacementRange: replacement,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: openingLocation, length: 0)
            )
        }

        return nil
    }

    public static func forwardEdit(
        text: String,
        selectedRange: NSRange,
        protectedSpans: (() -> [MarkdownSpan])? = nil
    ) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              selectedRange.length == 0 else {
            return nil
        }

        if let linkLikeEdit = emptyLinkLikeScaffoldForwardDeletionEdit(
            source: source,
            text: text,
            selectedRange: selectedRange
        ) {
            return linkLikeEdit
        }

        if let bracketPairEdit = emptyBracketLikePairForwardDeletionEdit(
            source: source,
            text: text,
            selectedRange: selectedRange
        ) {
            return bracketPairEdit
        }

        for delimiter in delimiters {
            let delimiterLength = delimiter.utf16.count
            let replacementLength = delimiterLength * 2
            guard selectedRange.location + replacementLength <= source.length,
                  !MarkdownInlineEscaping.isEscaped(location: selectedRange.location, in: text),
                  source
                      .substring(with: NSRange(location: selectedRange.location, length: replacementLength)) == delimiter +
                      delimiter else {
                continue
            }

            let replacement = NSRange(location: selectedRange.location, length: replacementLength)
            guard !intersectsExistingMarkup(replacement, text: text, protectedSpans: protectedSpans) else { return nil }
            return MarkdownInlineEdit(
                replacementRange: replacement,
                replacementString: "",
                selectedRangeAfterEdit: selectedRange
            )
        }

        return nil
    }

    private static func intersectsExistingMarkup(
        _ range: NSRange, text: String, protectedSpans: (() -> [MarkdownSpan])?
    ) -> Bool {
        let spans: [MarkdownSpan]
        if let protectedSpans {
            spans = protectedSpans()
        } else {
            let parser = MarkdownParser()
            let document = parser.parse(text)
            spans = document.spans + parser.nestedEmphasisSpans(text, blocks: document.blocks)
        }
        return spans.contains { span in
            guard span.contentRange.length > 0 else { return false }
            if span.kind == .code { return NSIntersectionRange(range, span.sourceRange).length > 0 }
            return NSIntersectionRange(range, span.openingMarkupRange).length > 0
                || NSIntersectionRange(range, span.closingMarkupRange).length > 0
        }
    }

    private static func emptyBracketLikePairDeletionEdit(
        source: NSString,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownInlineEdit? {
        for pair in bracketLikePairs {
            let openingLength = (pair.0 as NSString).length
            let closingLength = (pair.1 as NSString).length
            let openingLocation = selectedRange.location - openingLength
            let closingLocation = selectedRange.location

            guard openingLocation >= 0,
                  closingLocation + closingLength <= source.length,
                  !MarkdownInlineEscaping.isEscaped(location: openingLocation, in: text),
                  source.substring(with: NSRange(location: openingLocation, length: openingLength)) == pair.0,
                  source.substring(with: NSRange(location: closingLocation, length: closingLength)) == pair.1 else {
                continue
            }

            return MarkdownInlineEdit(
                replacementRange: NSRange(
                    location: openingLocation,
                    length: openingLength + closingLength
                ),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: openingLocation, length: 0)
            )
        }

        return nil
    }

    private static func emptyBracketLikePairForwardDeletionEdit(
        source: NSString,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownInlineEdit? {
        for pair in bracketLikePairs {
            let openingLength = (pair.0 as NSString).length
            let closingLength = (pair.1 as NSString).length
            guard selectedRange.location + openingLength + closingLength <= source.length,
                  !MarkdownInlineEscaping.isEscaped(location: selectedRange.location, in: text),
                  source.substring(with: NSRange(location: selectedRange.location, length: openingLength)) == pair.0,
                  source.substring(with: NSRange(
                      location: selectedRange.location + openingLength,
                      length: closingLength
                  )) == pair.1 else {
                continue
            }

            return MarkdownInlineEdit(
                replacementRange: NSRange(
                    location: selectedRange.location,
                    length: openingLength + closingLength
                ),
                replacementString: "",
                selectedRangeAfterEdit: selectedRange
            )
        }

        return nil
    }

    private static func emptyLinkLikeScaffoldDeletionEdit(
        source: NSString,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownInlineEdit? {
        for prefix in ["!", ""] {
            let prefixLength = prefix.utf16.count
            let openingBracketLocation = selectedRange.location - 1
            let replacementLocation = openingBracketLocation - prefixLength
            guard openingBracketLocation >= 0,
                  replacementLocation >= 0,
                  replacementLocation + prefixLength + 4 <= source.length,
                  !MarkdownInlineEscaping.isEscaped(location: replacementLocation, in: text) else {
                continue
            }

            let emptyScaffold = "\(prefix)[]()"
            guard source.substring(
                with: NSRange(location: replacementLocation, length: emptyScaffold.utf16.count)
            ) == emptyScaffold else {
                continue
            }

            return MarkdownInlineEdit(
                replacementRange: NSRange(location: replacementLocation, length: emptyScaffold.utf16.count),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: replacementLocation, length: 0)
            )
        }

        return nil
    }

    private static func emptyLinkLikeScaffoldForwardDeletionEdit(
        source: NSString,
        text: String,
        selectedRange: NSRange
    ) -> MarkdownInlineEdit? {
        for prefix in ["!", ""] {
            let emptyScaffold = "\(prefix)[]()"
            guard selectedRange.location + emptyScaffold.utf16.count <= source.length,
                  !MarkdownInlineEscaping.isEscaped(location: selectedRange.location, in: text),
                  source.substring(
                      with: NSRange(location: selectedRange.location, length: emptyScaffold.utf16.count)
                  ) == emptyScaffold else {
                continue
            }

            return MarkdownInlineEdit(
                replacementRange: NSRange(location: selectedRange.location, length: emptyScaffold.utf16.count),
                replacementString: "",
                selectedRangeAfterEdit: selectedRange
            )
        }

        return nil
    }
}
