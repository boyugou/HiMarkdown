import Foundation
import MarkdownCore
import MarkdownRender

/// A link that does not exist yet: the text to show, the address, and the
/// place it goes.
public struct MarkdownNewLink: Equatable, Sendable {
    public var text: String
    public var address: String
    /// The selected words, without spaces at their ends.
    public let range: NSRange
    private let words: String

    /// Starts from the selection. A selected address is the link's address, not its text.
    public init?(source: NSString, selection: NSRange) {
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return nil }
        let selected = source.substring(with: selection)
        words = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        range = words.isEmpty
            ? NSRange(location: selection.location, length: 0)
            : source.range(of: words, options: .literal, range: selection)
        address = MarkdownLinkPaste.address(in: words) ?? ""
        text = address.isEmpty
            ? MarkdownInlineEditor.flatteningInlineLinks(in: words)
                .components(separatedBy: .newlines).joined(separator: " ")
            : ""
    }

    public var canInsert: Bool {
        MarkdownExistingLink.allowsDestination(address.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Puts the link in place of the selected words, with the caret behind it.
    /// Nil when the words are not there any more.
    public func edit(in source: NSString, syntaxOptions: MarkdownSyntaxOptions) -> MarkdownInlineEdit? {
        guard canInsert, MarkdownSelectionRangeValidator.isValid(range, in: source),
              source.substring(with: range).isLiterallyEqual(to: words) else { return nil }
        let destination = Self.completeAddress(address.trimmingCharacters(in: .whitespacesAndNewlines))
        let label = text.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let link: String
        if label.isEmpty, MarkdownLinkPaste.address(in: destination) != nil,
           !destination.contains(where: { "<> ".contains($0) }) {
            link = "<\(destination)>"
        } else {
            let shown = label.isEmpty ? destination : label
            let literal = MarkdownInlineEditor.markdownDestinationLiteral(destination)
            let formatted = "[\(shown)](\(literal))"
            // The text may carry Markdown of its own. When that breaks the link, it is plain text.
            link = Self.isOneLink(formatted, label: shown, syntaxOptions: syntaxOptions)
                ? formatted
                : MarkdownLinkPaste.link(plainLabel: shown, address: destination)
        }
        return MarkdownInlineEdit(
            replacementRange: range, replacementString: link,
            selectedRangeAfterEdit: NSRange(location: range.location + link.utf16.count, length: 0)
        )
    }

    private static func isOneLink(_ markdown: String, label: String, syntaxOptions: MarkdownSyntaxOptions) -> Bool {
        let whole = NSRange(location: 0, length: markdown.utf16.count)
        return MarkdownParser(syntaxOptions: syntaxOptions).parseInlineSpans(markdown).contains { span in
            guard case .link = span.kind else { return false }
            return span.sourceRange == whole && span.contentRange.length == label.utf16.count
        }
    }

    /// People type `example.com` and `name@example.com`. Without a scheme these
    /// would be files next to the document.
    static func completeAddress(_ address: String) -> String {
        guard address.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#, options: .regularExpression) == nil else {
            return address
        }
        if address.range(of: #"^[^\s@/]+@[^\s@/]+\.[^\s@/.]+$"#, options: .regularExpression) != nil {
            return "mailto:" + address
        }
        let host = address.prefix { !"/?#".contains($0) }
        guard host.range(
            of: #"^([\p{L}\p{N}][\p{L}\p{N}-]*\.)+\p{L}{2,}$"#, options: .regularExpression
        ) != nil else { return address }
        let ending = host.split(separator: ".").last.map { $0.lowercased() } ?? ""
        return fileExtensions.contains(ending) ? address : "https://" + address
    }

    private static let fileExtensions: Set<String> = [
        "md", "markdown", "mdown", "txt", "rtf", "html", "htm", "pdf", "doc", "docx", "pages", "csv", "xls", "xlsx",
        "json", "xml", "yaml", "yml", "png", "jpg", "jpeg", "gif", "svg", "webp", "heic", "mp", "mov", "zip", "tex"
    ]
}
