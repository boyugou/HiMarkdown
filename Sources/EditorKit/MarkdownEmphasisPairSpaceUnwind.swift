import Foundation
import MarkdownCore

/// Unwinds an auto-paired emphasis delimiter when the user types a space inside
/// it. Auto-pairing turns a typed `*` into `*|*` (caret between). That is right
/// for emphasis (`*word*`), but a `*` (or `_`) followed by a space can never
/// open emphasis in CommonMark — it is a list/thematic-break marker (`* item`,
/// `***`). Without this, typing `* ` to start a bullet leaves the auto-paired
/// closing `*` stranded as content (`* buy milk` becomes the item `buy milk*`).
///
/// When the caret sits inside an empty single `*|*` / `_|_` pair and a space is
/// typed, replace the orphan closing delimiter with that space, collapsing
/// `*|*` to `* ` — a clean marker. Restricted to a SINGLE emphasis delimiter so
/// strong (`**`) / strikethrough / code pairs are untouched.
public enum MarkdownEmphasisPairSpaceUnwind {
    private static let unwindableDelimiters: Set<String> = ["*", "_"]

    public static func edit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              selectedRange.length == 0 else {
            return nil
        }
        let caret = selectedRange.location
        guard caret >= 1, caret < source.length else { return nil }

        let before = source.substring(with: NSRange(location: caret - 1, length: 1))
        let after = source.substring(with: NSRange(location: caret, length: 1))
        guard before == after, unwindableDelimiters.contains(before) else { return nil }

        // Only a SINGLE empty pair: bail if the same delimiter abuts on either
        // side, which would make this part of `**`/`__`/`***`, not an emphasis
        // opener auto-pair.
        if caret >= 2, source.substring(with: NSRange(location: caret - 2, length: 1)) == before {
            return nil
        }
        if caret + 1 < source.length, source.substring(with: NSRange(location: caret + 1, length: 1)) == before {
            return nil
        }
        // A backslash-escaped opener is a literal character, not an auto-pair.
        guard !MarkdownInlineEscaping.isEscaped(location: caret - 1, in: text) else { return nil }

        // Replace the orphan closing delimiter with the typed space: `*|*` -> `* `.
        return MarkdownInlineEdit(
            replacementRange: NSRange(location: caret, length: 1),
            replacementString: " ",
            selectedRangeAfterEdit: NSRange(location: caret + 1, length: 0)
        )
    }
}
