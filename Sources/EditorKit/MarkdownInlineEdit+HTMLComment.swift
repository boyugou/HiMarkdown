import Foundation
import MarkdownCore

public extension MarkdownInlineEditor {
    /// Wraps the selection in an HTML comment (`<!-- … -->`), or inserts an
    /// empty comment at the caret. Toggles off when the selection already
    /// spans or sits inside surrounding comment markers, so the same command
    /// hides and reveals the same region — useful for parking a draft passage
    /// without deleting it.
    ///
    /// Inserts `<!-- … -->` with one padding space inside each marker so the
    /// content reads naturally and so a single-keystroke unwrap is unambiguous.
    static func htmlCommentEdit(text: String, selectedRange: NSRange) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let openMarker = "<!-- "
        let closeMarker = " -->"
        let openLength = (openMarker as NSString).length
        let closeLength = (closeMarker as NSString).length

        if selectedRange.length == 0 {
            guard !isInsideComment(selectedRange.location, in: source) else { return nil }
            let replacement = openMarker + closeMarker
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: replacement,
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + openLength,
                    length: 0
                )
            )
        }

        guard let range = Range(selectedRange, in: text) else { return nil }
        let selectedText = String(text[range])

        if selectedText.hasPrefix(openMarker), selectedText.hasSuffix(closeMarker),
           selectedText.count > openLength + closeLength {
            let inner = String(selectedText.dropFirst(openLength).dropLast(closeLength))
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: inner,
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location,
                    length: (inner as NSString).length
                )
            )
        }

        let openStart = selectedRange.location - openLength
        let closeStart = selectedRange.location + selectedRange.length
        if openStart >= 0, closeStart + closeLength <= source.length,
           source.substring(with: NSRange(location: openStart, length: openLength)) == openMarker,
           source.substring(with: NSRange(location: closeStart, length: closeLength)) == closeMarker {
            return MarkdownInlineEdit(
                replacementRange: NSRange(
                    location: openStart,
                    length: openLength + selectedRange.length + closeLength
                ),
                replacementString: selectedText,
                selectedRangeAfterEdit: NSRange(location: openStart, length: selectedRange.length)
            )
        }

        guard !isInsideComment(selectedRange.location, in: source) else { return nil }
        let replacement = openMarker + selectedText + closeMarker
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + openLength,
                length: selectedRange.length
            )
        )
    }

    /// Comments do not nest. The first closing marker would end the outer one
    /// and show the rest of it as text.
    private static func isInsideComment(_ location: Int, in source: NSString) -> Bool {
        let before = NSRange(location: 0, length: location)
        let opening = source.range(of: "<!--", options: .backwards, range: before)
        guard opening.location != NSNotFound else { return false }
        let closing = source.range(of: "-->", options: .backwards, range: before)
        return closing.location == NSNotFound || closing.location < opening.location
    }
}
