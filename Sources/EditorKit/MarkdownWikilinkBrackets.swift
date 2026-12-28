import Foundation
import MarkdownCore

/// A Chinese or Japanese keyboard writes `【` or `［` where a link needs `[`. Two of them
/// become the brackets of a link by name.
public enum MarkdownWikilinkBrackets {
    /// The change after somebody has written the second of two such brackets at the caret.
    public static func edit(in source: NSString, caret: Int) -> MarkdownInlineEdit? {
        guard caret >= 2, caret <= source.length else { return nil }
        let typed = NSRange(location: caret - 2, length: 2)
        switch source.substring(with: typed) {
        case "【【", "［［":
            guard !MarkdownProseContext.isLiteral(before: typed.location, in: source) else { return nil }
            // Some keyboards write the closing brackets too.
            var end = caret
            while end < source.length, end - caret < 2,
                  [0x3011, 0xFF3D].contains(source.character(at: end)) { end += 1 }
            let closes = end > caret || end == source.length || isGap(source.character(at: end))
            return MarkdownInlineEdit(
                replacementRange: NSRange(location: typed.location, length: end - typed.location),
                replacementString: closes ? "[[]]" : "[[", selectedRangeAfterEdit: NSRange(location: caret, length: 0)
            )
        case "】】", "］］":
            guard MarkdownWikilinkDraft(in: source, caret: typed.location) != nil else { return nil }
            let isClosed = source.length >= caret + 2
                && source.substring(with: NSRange(location: caret, length: 2)) == "]]"
            return MarkdownInlineEdit(
                replacementRange: NSRange(location: typed.location, length: isClosed ? 4 : 2),
                replacementString: "]]", selectedRangeAfterEdit: NSRange(location: caret, length: 0)
            )
        default: return nil
        }
    }

    /// Whether the brackets can be closed at once in front of this character.
    private static func isGap(_ character: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(character) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.punctuationCharacters
            .contains(scalar)
    }
}
