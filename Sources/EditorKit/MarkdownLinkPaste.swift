import Foundation
import MarkdownCore

/// An address pasted over text makes a link of that text. Pasted over a link,
/// it becomes the link's new address.
public enum MarkdownLinkPaste {
    public struct Edit {
        public let replacements: [(range: NSRange, replacement: String)]
        /// The end of the last linked text, in the edited document.
        public let caret: Int
    }

    /// The clipboard's text when all of it is an address with a known scheme.
    /// `example.com` alone is as likely a word as a link.
    public static func address(in text: String?) -> String? {
        guard let address = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let scheme = URL(string: address)?.scheme?.lowercased(),
              ["http", "https", "mailto", "file"].contains(scheme) else { return nil }
        return address
    }

    /// Nil when a selection cannot become one link: an ordinary paste then
    /// keeps its ordinary meaning. `links` are the document's link spans.
    public static func edit(
        address: String, over selections: [NSRange], in source: NSString, links: [MarkdownSpan]
    ) -> Edit? {
        var replacements: [(range: NSRange, replacement: String)] = []
        var visited = Set<NSRange>()
        var delta = 0
        var caret: Int?
        for range in selections where range.length > 0 {
            let edit: MarkdownInlineEdit
            if let link = MarkdownExistingLink.enclosing(range, in: source, spans: links, includesMarkup: false) {
                guard visited.insert(link.span.sourceRange).inserted else { continue }
                let label = link.containsLabel(range) ? range : link.span.contentRange
                if link.destination.isLiterallyEqual(to: address) {
                    caret = NSMaxRange(label) + delta
                    continue
                }
                guard let change = link.updatingDestination(to: address, source: source, selection: label)
                else { return nil }
                edit = change
            } else {
                // Part of a link plus the text around it cannot be wrapped again.
                guard !links.contains(where: { NSIntersectionRange($0.sourceRange, range).length > 0 })
                else { return nil }
                let selectedText = source.substring(with: range)
                guard !selectedText.contains(where: { $0.isNewline || $0 == "[" || $0 == "]" }),
                      let insertion = MarkdownInlineEditor.linkEdit(
                          text: source as String, selectedRange: range, destination: address
                      ) else { return nil }
                edit = insertion
            }
            replacements.append((edit.replacementRange, edit.replacementString))
            caret = NSMaxRange(edit.selectedRangeAfterEdit) + delta
            delta += edit.replacementString.utf16.count - edit.replacementRange.length
        }
        return caret.map { Edit(replacements: replacements, caret: $0) }
    }

    /// Markdown for a link with a label that is plain text, not Markdown.
    public static func link(plainLabel: String, address: String) -> String {
        let literal = plainLabel.reduce(into: "") { result, character in
            if ["\\", "[", "]"].contains(character) { result.append("\\") }
            result.append(character)
        }
        return "[\(literal)](\(MarkdownInlineEditor.markdownDestinationLiteral(address)))"
    }
}
