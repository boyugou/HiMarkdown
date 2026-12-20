import Foundation
import MarkdownCore

public extension MarkdownInlineEditor {
    /// Wraps the selection in wikilink brackets (`[[…]]`) or inserts empty
    /// wikilink brackets at the caret. Toggles off when the selection (or its
    /// immediate surroundings) is already wrapped, so the same command undoes
    /// itself like the other inline-style toggles.
    static func wikilinkEdit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        if selectedRange.length == 0 {
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: "[[]]",
                selectedRangeAfterEdit: NSRange(location: selectedRange.location + 2, length: 0)
            )
        }

        guard let range = Range(selectedRange, in: text) else { return nil }
        let selectedText = String(text[range])

        if selectedText.hasPrefix("[["), selectedText.hasSuffix("]]"), selectedText.count > 4 {
            let inner = String(selectedText.dropFirst(2).dropLast(2))
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: inner,
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location,
                    length: (inner as NSString).length
                )
            )
        }

        let openLocation = selectedRange.location - 2
        let closeLocation = selectedRange.location + selectedRange.length
        if openLocation >= 0, closeLocation + 2 <= source.length,
           source.substring(with: NSRange(location: openLocation, length: 2)) == "[[",
           source.substring(with: NSRange(location: closeLocation, length: 2)) == "]]" {
            return MarkdownInlineEdit(
                replacementRange: NSRange(location: openLocation, length: selectedRange.length + 4),
                replacementString: selectedText,
                selectedRangeAfterEdit: NSRange(location: openLocation, length: selectedRange.length)
            )
        }

        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: "[[\(selectedText)]]",
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + 2,
                length: selectedRange.length
            )
        )
    }

    static func imageEdit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        markdownLinkLikeEdit(
            text: text,
            selectedRange: selectedRange,
            prefix: "!",
            wrapSelectionLocationOffset: 4,
            emptySelectionLocationOffset: 2
        )
    }

    static func linkEdit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        // If the selection is itself a URL, use it as the destination and place
        // the cursor in the (empty) link-text brackets — the user almost always
        // wants `[|](https://…)`, not the URL as the visible text.
        if selectedRange.length > 0,
           let range = Range(selectedRange, in: text) {
            let selected = String(text[range])
            if isLinkDestinationLike(selected) {
                let replacement = "[](\(markdownDestinationLiteral(selected)))"
                return MarkdownInlineEdit(
                    replacementRange: selectedRange,
                    replacementString: replacement,
                    selectedRangeAfterEdit: NSRange(location: selectedRange.location + 1, length: 0)
                )
            }
        }
        return markdownLinkLikeEdit(
            text: text,
            selectedRange: selectedRange,
            prefix: "",
            wrapSelectionLocationOffset: 3,
            emptySelectionLocationOffset: 1
        )
    }

    /// Heuristic: the text looks like a URL/destination worth using as a link
    /// target — an http(s) URL, a `www.` host, or a `scheme:rest` URL (mailto:,
    /// etc.) — and contains no whitespace. A bare `host.tld` with no scheme is
    /// deliberately not matched (too many false positives, e.g. `foo.bar`).
    private static func isLinkDestinationLike(_ text: String) -> Bool {
        guard !text.contains(where: { $0 == " " || $0 == "\t" || $0.isNewline }) else { return false }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.") || lower
            .hasPrefix("mailto:") {
            return true
        }
        // `scheme:rest` where the scheme is all letters (e.g. `mailto:`, `tel:`).
        if let schemeEnd = lower.firstIndex(of: ":"), schemeEnd > lower.startIndex,
           lower[lower.startIndex..<schemeEnd].allSatisfy({ $0.isLetter }) {
            return true
        }
        return false
    }

    static func linkEdit(text: String, selectedRange: NSRange, destination: String) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              selectedRange.length > 0,
              let range = Range(selectedRange, in: text),
              !destination.isEmpty else {
            return nil
        }

        let selectedText = String(text[range])
        let replacement = "[\(selectedText)](\(markdownDestinationLiteral(destination)))"
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    static func markdownDestinationLiteral(_ destination: String) -> String {
        // `<` / `>` are not valid in a URL and would terminate the `<…>`
        // angle-destination form early (the parser closes at the first `>`),
        // producing a truncated/invalid link. Percent-encode them so the
        // destination round-trips in either the bare or angle form.
        let sanitized = destination
            .replacingOccurrences(of: "<", with: "%3C")
            .replacingOccurrences(of: ">", with: "%3E")
        // Either paren forces the angle form: the parser balances parens in a bare
        // destination, so a lone `(` (e.g. `…/a(b`) would make it reject the link.
        guard sanitized.contains(where: { "() \t".contains($0) }) else { return sanitized }
        return "<\(sanitized)>"
    }

    private static func markdownLinkLikeEdit(
        text: String,
        selectedRange: NSRange,
        prefix: String,
        wrapSelectionLocationOffset: Int,
        emptySelectionLocationOffset: Int
    ) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        guard let range = Range(selectedRange, in: text) else {
            return nil
        }

        let selectedText = String(text[range])
        if let unwrappedEdit = editByRemovingLinkLikeMarkup(
            text: text,
            selectedRange: selectedRange,
            selectedText: selectedText,
            prefix: prefix
        ) {
            return unwrappedEdit
        }

        // A selection CONTAINING links flattens them to their text first:
        // `see [a](b)` becomes `[see a]()`, never nested brackets.
        let flattenedText = flatteningInlineLinks(in: selectedText)
        let replacement = "\(prefix)[\(flattenedText)]()"
        let flattenedLength = (flattenedText as NSString).length
        let destinationLocation = selectedRange.location + flattenedLength + wrapSelectionLocationOffset
        let selectionLocation = selectedRange.length == 0
            ? selectedRange.location + emptySelectionLocationOffset
            : destinationLocation

        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: selectionLocation, length: 0)
        )
    }
}
