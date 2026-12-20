import Foundation
import MarkdownCore

/// Toggles `<u>…</u>` underline around the selection.
///
/// Underline has no native Markdown delimiter, so it is expressed with the
/// parser's allow-listed `<u>` inline tag. That delimiter is asymmetric (open
/// `<u>`, close `</u>`), which is why underline gets its own editor rather than
/// reusing the symmetric `MarkdownInlineEditor` path. Behavior mirrors the other
/// inline toggles: a selection already underlined (its own range, surrounded, or
/// enclosing it) un-wraps; otherwise the selection is wrapped, with delimiters
/// hugging the content so leading/trailing whitespace stays outside the tags.
public enum MarkdownUnderlineEditor {
    private static let open = "<u>"
    private static let close = "</u>"
    private static var openLength: Int { (open as NSString).length }
    private static var closeLength: Int { (close as NSString).length }

    public static func edit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else { return nil }
        return toggleOff(source: source, selectedRange: selectedRange)
            ?? toggleOn(source: source, selectedRange: selectedRange)
    }

    private static func toggleOff(source: NSString, selectedRange: NSRange) -> MarkdownInlineEdit? {
        // The selection is exactly `<u>inner</u>`: strip the tags it contains.
        if selectedRange.length > openLength + closeLength {
            let selected = source.substring(with: selectedRange) as NSString
            if selected.substring(to: openLength) == open,
               selected.substring(from: selected.length - closeLength) == close {
                let inner = selected.substring(with: NSRange(
                    location: openLength,
                    length: selected.length - openLength - closeLength
                ))
                return MarkdownInlineEdit(
                    replacementRange: selectedRange,
                    replacementString: inner,
                    selectedRangeAfterEdit: NSRange(
                        location: selectedRange.location,
                        length: (inner as NSString).length
                    )
                )
            }
        }

        // The selection's content is enclosed by an `<u>…</u>` pair (tags just
        // outside the selection, or a wider span surrounding it): remove the pair.
        guard let span = enclosingUnderlineSpan(source: source, selection: selectedRange) else {
            return nil
        }
        let contentLocation = span.location + openLength
        let contentLength = span.length - openLength - closeLength
        let content = source.substring(with: NSRange(location: contentLocation, length: contentLength))
        // Map the selection back into the now-tagless content so the same text
        // stays selected after the edit.
        let newSelectionLocation = selectedRange.location - openLength
        return MarkdownInlineEdit(
            replacementRange: span,
            replacementString: content,
            selectedRangeAfterEdit: NSRange(location: newSelectionLocation, length: selectedRange.length)
        )
    }

    private static func toggleOn(source: NSString, selectedRange: NSRange) -> MarkdownInlineEdit? {
        let selectedText = source.substring(with: selectedRange)

        if selectedText.isEmpty {
            // Insert an empty pair with the caret between the tags.
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: open + close,
                selectedRangeAfterEdit: NSRange(location: selectedRange.location + openLength, length: 0)
            )
        }

        let leadingWhitespace = selectedText.prefix { $0 == " " || $0 == "\t" }
        let trailingWhitespace = String(selectedText.reversed().prefix { $0 == " " || $0 == "\t" }.reversed())
        let coreStart = selectedText.index(selectedText.startIndex, offsetBy: leadingWhitespace.count)
        let coreEnd = selectedText.index(selectedText.endIndex, offsetBy: -trailingWhitespace.count)
        let core = coreStart < coreEnd ? String(selectedText[coreStart..<coreEnd]) : ""

        guard !core.isEmpty else {
            // Whitespace-only selection: wrap as-is, caret after the open tag.
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: open + selectedText + close,
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + openLength,
                    length: selectedRange.length
                )
            )
        }

        let replacement = String(leadingWhitespace) + open + core + close + trailingWhitespace
        let leadingLength = (String(leadingWhitespace) as NSString).length
        let coreLength = (core as NSString).length
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + leadingLength + openLength,
                length: coreLength
            )
        )
    }

    /// The narrowest `<u>…</u>` whose content region fully contains `selection`,
    /// or `nil` when the selection is not inside an underline span. Pairs tags
    /// left-to-right (non-nested), which matches how `<u>` is used in practice.
    private static func enclosingUnderlineSpan(source: NSString, selection: NSRange) -> NSRange? {
        let selectionEnd = NSMaxRange(selection)
        var openLocation: Int?
        var best: NSRange?
        var cursor = 0
        while cursor < source.length {
            if substring(source, at: cursor, equals: open) {
                if openLocation == nil { openLocation = cursor }
                cursor += openLength
            } else if substring(source, at: cursor, equals: close) {
                if let start = openLocation {
                    let span = NSRange(location: start, length: cursor + closeLength - start)
                    let contentStart = start + openLength
                    let contentEnd = cursor
                    if selection.location >= contentStart, selectionEnd <= contentEnd {
                        best = span
                    }
                    openLocation = nil
                }
                cursor += closeLength
            } else {
                cursor += 1
            }
        }
        return best
    }

    private static func substring(_ source: NSString, at location: Int, equals token: String) -> Bool {
        let tokenLength = (token as NSString).length
        guard location + tokenLength <= source.length else { return false }
        return source.substring(with: NSRange(location: location, length: tokenLength)) == token
    }
}
