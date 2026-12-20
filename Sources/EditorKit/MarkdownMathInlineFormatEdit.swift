import Foundation
import MarkdownCore

/// Bold/italic formatting for a selection inside math, where the Markdown
/// delimiters (`**`, `*`) are not valid LaTeX. Bold wraps the selection in
/// `\mathbf{…}` and italic in `\mathit{…}` (the conventional general-purpose
/// math macros), toggling the wrapper off when the selection already is one.
/// Styles with no math equivalent (code, strikethrough, highlight, inline math)
/// return `nil` so the caller falls back to its normal handling.
public enum MarkdownMathInlineFormatEdit {
    /// The LaTeX macro name for a style, or `nil` when the style has no math
    /// formatting equivalent.
    public static func macro(for style: MarkdownInlineStyle) -> String? {
        switch style {
        case .strong: return "mathbf"
        case .emphasis: return "mathit"
        // `\cancel` (from the bundled `cancel` package) is math's strike-through;
        // Markdown `~~…~~` is not valid LaTeX.
        case .strikethrough: return "cancel"
        case .code, .inlineMath, .highlight: return nil
        }
    }

    public static func edit(text: String, selectedRange: NSRange, style: MarkdownInlineStyle) -> MarkdownInlineEdit? {
        guard let macro = macro(for: style) else { return nil }
        return wrap(text: text, selectedRange: selectedRange, macro: macro)
    }

    /// The math underline edit (`\underline{…}`), the in-math counterpart of the
    /// `<u>…</u>` underline command. `\underline` is core LaTeX, so unlike bold
    /// there is no macro ambiguity.
    public static func underlineEdit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        wrap(text: text, selectedRange: selectedRange, macro: "underline")
    }

    private static func wrap(text: String, selectedRange: NSRange, macro: String) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              let range = Range(selectedRange, in: text) else {
            return nil
        }

        let selected = String(text[range])
        let open = "\\\(macro){"
        let close = "}"

        // Toggle off when the selection is exactly the wrapped form.
        if selected.hasPrefix(open), selected.hasSuffix(close), selected.count >= open.count + close.count {
            let innerStart = selected.index(selected.startIndex, offsetBy: open.count)
            let innerEnd = selected.index(selected.endIndex, offsetBy: -close.count)
            let inner = String(selected[innerStart..<innerEnd])
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: inner,
                selectedRangeAfterEdit: NSRange(location: selectedRange.location, length: (inner as NSString).length)
            )
        }

        let replacement = open + selected + close
        let openLength = (open as NSString).length
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + openLength,
                length: (selected as NSString).length
            )
        )
    }
}
