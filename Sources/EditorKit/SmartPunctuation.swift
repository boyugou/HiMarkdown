import Foundation
import MarkdownCore

/// Pure smart-typography substitutions applied as the user types, when the
/// "Smart Punctuation" preference is on: straight quotes become curly quotes,
/// `--` becomes an en dash, and a further `-` upgrades it to an em dash
/// (`---` → —), matching common prose typography.
///
/// The decision is made from the character being typed and the text
/// immediately before the insertion point. Quote direction follows the
/// preceding character: an opening quote after start-of-text / whitespace /
/// an opening bracket, a closing quote otherwise. The caller is responsible
/// for NOT invoking this inside code spans, code blocks, or math (where
/// literal punctuation must be preserved).
public enum SmartPunctuation {
    /// A substitution: replace the `replaceLength` characters ending at the
    /// insertion point's left edge plus the typed character with `replacement`.
    /// For a typed quote `replaceLength` is 0 (insert curly in place of the
    /// straight quote). For `--` → en dash and en dash → em dash it is 1 (the
    /// single preceding `-` or `–`).
    public struct Substitution: Equatable {
        public let replacement: String
        public let replaceLengthBeforeCaret: Int
    }

    /// Looks behind a UTF-16 caret in native text storage. Quote direction needs
    /// the preceding character, and a dash may also need the character before
    /// the hyphen. Keep the entire grapheme at the beginning of that prefix.
    public static func substitution(
        forTyped character: String,
        in source: NSString,
        at caret: Int,
        preferEmDashes: Bool = false
    ) -> Substitution? {
        guard character == "\"" || character == "'" || character == "-",
              caret >= 0, caret <= source.length else { return nil }
        let start = caret > 0 ? source.rangeOfComposedCharacterSequence(at: max(0, caret - 2)).location : 0
        let precedingText = source.substring(with: NSRange(location: start, length: caret - start))
        switch character {
        case "\"":
            return Substitution(
                replacement: opensQuote(after: precedingText) ? "\u{201C}" : "\u{201D}",
                replaceLengthBeforeCaret: 0
            )
        case "'":
            return Substitution(
                replacement: opensQuote(after: precedingText) ? "\u{2018}" : "\u{2019}",
                replaceLengthBeforeCaret: 0
            )
        case "-":
            // A hyphen typed right after an en dash (itself produced from `--`)
            // upgrades it to an em dash, so `---` typed in sequence becomes `—`.
            // Only fires mid-line because the en dash can only have been produced
            // mid-line (the `--` rule below is line-start guarded), so a `---`
            // thematic break at the start of a line is never touched. With
            // em-dash preference on there is no en dash to upgrade, so this is
            // skipped (the third hyphen stays literal next to the em dash).
            if !preferEmDashes, precedingText.hasSuffix("\u{2013}") {
                return Substitution(replacement: "\u{2014}", replaceLengthBeforeCaret: 1)
            }
            // `--` → en dash (or em dash directly when preferred), but never a
            // third hyphen (`---` thematic break) and never at line start
            // (list/setext markers).
            if precedingText.hasSuffix("-"), !precedingText.hasSuffix("--") {
                guard !isMarkdownMarkerLine(before: caret - 1, in: source) else { return nil }
                return Substitution(replacement: preferEmDashes ? "\u{2014}" : "\u{2013}", replaceLengthBeforeCaret: 1)
            }
            return nil
        default:
            return nil
        }
    }

    public static func substitution(
        forTyped character: String,
        precedingText: String,
        preferEmDashes: Bool = false
    ) -> Substitution? {
        let source = precedingText as NSString
        return substitution(forTyped: character, in: source, at: source.length, preferEmDashes: preferEmDashes)
    }

    /// While a line can still be a table separator or a (possibly quoted)
    /// thematic break, a second hyphen is Markdown syntax. Prose almost
    /// always ends this scan at the first non-space character.
    private static func isMarkdownMarkerLine(before offset: Int, in source: NSString) -> Bool {
        var index = offset
        while index > 0 {
            index -= 1
            switch source.character(at: index) {
            case 0x20, 0x09, 0x3E, 0x7C, 0x3A, 0x2D: // space, tab, >, |, :, -
                continue
            case 0x0A, 0x0D, 0x85, 0x2028, 0x2029:
                return true
            default:
                return false
            }
        }
        return true
    }

    private static func opensQuote(after precedingText: String) -> Bool {
        guard let last = precedingText.last else { return true }
        if last.isWhitespace { return true }
        return "([{\u{201C}\u{2018}".contains(last)
    }
}
