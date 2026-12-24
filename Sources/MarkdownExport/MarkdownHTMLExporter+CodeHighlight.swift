import EditorKit
import Foundation
import MarkdownCore
import MarkdownRender
import PlatformKit

extension MarkdownHTMLExporter {
    /// The address of a page in a folder that was exported to HTML: `[[Page]]` is
    /// `Page.html`, and `[[Page#Fun Facts]]` is `Page.html#fun-facts`.
    static func wikilinkHref(from target: String) -> String {
        guard let link = MarkdownWikilink(target: target) else { return target }
        guard var name = link.path.last else { return link.heading ?? "" }
        if !link.namesAttachment {
            if MarkdownFileTypes.isDocument(name: name) { name = (name as NSString).deletingPathExtension }
            name += ".html"
        }
        let path = (link.path.dropLast() + [name]).joined(separator: "/")
            // These would end the path.
            .replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "#", with: "%23")
            .replacingOccurrences(of: "?", with: "%3F")
        return path + (link.heading ?? "")
    }

    /// Renders a fenced code body as syntax-highlighted HTML: each classified
    /// token is wrapped in `<span class="hl-<kind>">` (keyword, string, number,
    /// comment, type, attribute), and gaps plus the unclassified kinds
    /// (identifier, punctuation) are emitted as escaped plain text. Falls back
    /// to plain escaped text when no highlighter matches the language, so
    /// unknown languages export uncolored rather than wrong.
    ///
    /// The `hl-*` classes are styled by the export stylesheet (light/dark) and
    /// can be overridden by Custom Export CSS, so exported code highlighting is
    /// themeable just like the editor's.
    static func highlightedCodeHTML(_ source: String, language: String) -> String {
        guard let tokens = SyntaxHighlightDispatcher.tokens(in: source, language: language) else {
            return escapeHTML(source)
        }
        let ns = source as NSString
        var html = ""
        var cursor = 0
        for token in tokens.sorted(by: { $0.range.location < $1.range.location }) {
            guard token.range.location >= cursor,
                  token.range.length > 0,
                  NSMaxRange(token.range) <= ns.length else { continue }
            if token.range.location > cursor {
                html += escapeHTML(ns.substring(with: NSRange(location: cursor, length: token.range.location - cursor)))
            }
            let text = escapeHTML(ns.substring(with: token.range))
            switch token.kind {
            case .identifier, .punctuation:
                html += text
            default:
                html += "<span class=\"hl-\(token.kind.rawValue)\">\(text)</span>"
            }
            cursor = NSMaxRange(token.range)
        }
        if cursor < ns.length {
            html += escapeHTML(ns.substring(from: cursor))
        }
        return html
    }
}
