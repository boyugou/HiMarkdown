import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownHTMLExporter {
    /// Maps a wikilink target to an exported-HTML href: a bare page name links
    /// to its sibling `.html` (`[[Page]]` → `Page.html`), so a folder exported
    /// to HTML stays navigable; a `#section` anchor is preserved
    /// (`[[Page#Heading]]` → `Page.html#Heading`); a same-document anchor links
    /// in-page (`[[#Heading]]` → `#Heading`); and an explicit extension is kept
    /// (`[[diagram.png]]` → `diagram.png`).
    static func wikilinkHref(from target: String) -> String {
        let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let filePart = parts.first.map(String.init) ?? ""
        let anchor = parts.count > 1 ? String(parts[1]) : nil
        if filePart.isEmpty {
            return anchor.map { "#\($0)" } ?? ""
        }
        let file = (filePart as NSString).pathExtension.isEmpty ? "\(filePart).html" : filePart
        return anchor.map { "\(file)#\($0)" } ?? file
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
