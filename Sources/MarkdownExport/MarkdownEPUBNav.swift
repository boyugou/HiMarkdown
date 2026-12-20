import EditorKit
import Foundation
import MarkdownCore

/// Builds the EPUB 3 navigation document (`nav.xhtml`) for a Markdown source.
///
/// The table of contents is derived from the document's heading blocks: each
/// heading becomes an `<li><a>` entry linking into `content.xhtml` via the same
/// slug `id` the HTML exporter assigns headings (`MarkdownHeadingSlug`), so the
/// nav links resolve to the matching anchors in the content document. Headings
/// nest by level into nested `<ol>` lists, the structure EPUB 3 readers expect
/// in a `<nav epub:type="toc">`. A document with no headings still gets a single
/// top-level entry pointing at the content document so the ToC is never empty.
enum MarkdownEPUBNav {
    struct Heading {
        let level: Int
        let slug: String
        let text: String
    }

    /// The document's headings in source order, each carrying its level, anchor
    /// slug (matching the HTML exporter), and plain display text (inline markup
    /// stripped). Empty when the document has no headings.
    static func headings(from source: String, syntaxOptions: MarkdownSyntaxOptions) -> [Heading] {
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        let nsSource = source as NSString
        var seen: [String: Int] = [:]
        var result: [Heading] = []
        for block in parsed.blocks.sorted(by: { $0.sourceRange.location < $1.sourceRange.location }) {
            guard case let .heading(level) = block.kind else { continue }
            let rawText = nsSource.substring(with: block.contentRange)
            let candidate = MarkdownHeadingSlug.anchorSlug(for: rawText)
            // Match the HTML exporter's duplicate-slug disambiguation (`-1`,
            // `-2`, …) so nav links resolve to the right anchor when two
            // headings share text.
            let slug: String
            if let count = seen[candidate] {
                seen[candidate] = count + 1
                slug = "\(candidate)-\(count)"
            } else {
                seen[candidate] = 1
                slug = candidate
            }
            let display = MarkdownHeadingSlug.strippedMarkup(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(Heading(
                level: max(1, min(6, level)),
                slug: slug,
                text: display.isEmpty ? candidate : display
            ))
        }
        return result
    }

    /// The complete `nav.xhtml` content document for `headings`.
    static func document(title: String, language: String, headings: [Heading]) -> String {
        let list = headings.isEmpty
            ? "<ol>\n<li><a href=\"content.xhtml\">\(escapeXML(title))</a></li>\n</ol>"
            : nestedList(headings)
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(language)" lang="\(language)">
        <head>
        <meta charset="utf-8"/>
        <title>\(escapeXML(title))</title>
        </head>
        <body>
        <nav epub:type="toc" id="toc">
        <h1>\(escapeXML(title))</h1>
        \(list)
        </nav>
        </body>
        </html>
        """
    }

    /// A nested `<ol>` of heading links, indenting deeper levels into child
    /// lists. Levels are normalized to the shallowest heading so a document that
    /// starts at `##` still produces a top-level entry.
    private static func nestedList(_ headings: [Heading]) -> String {
        guard let baseLevel = headings.map(\.level).min() else { return "" }
        var html = ""
        var openDepths: [Int] = []
        var previousDepth = -1
        for heading in headings {
            // Clamp so the first heading sits at the root (depth 0) and no entry
            // nests more than one level deeper than the previous. This keeps the
            // nav a single root <ol> (EPUB 3's nav content model) even when a
            // deeper heading precedes a shallower one (e.g. an H2 before any H1),
            // and avoids skipping a nesting level when headings jump (H1 -> H3).
            let depth = max(0, min(heading.level - baseLevel, previousDepth + 1))
            previousDepth = depth
            while let top = openDepths.last, top > depth {
                html += "</li></ol>"
                openDepths.removeLast()
            }
            if let top = openDepths.last, top == depth {
                html += "</li>"
            } else {
                html += "<ol>"
                openDepths.append(depth)
            }
            html += "<li><a href=\"content.xhtml#\(escapeXML(heading.slug))\">\(escapeXML(heading.text))</a>"
        }
        while !openDepths.isEmpty {
            html += "</li></ol>"
            openDepths.removeLast()
        }
        return html
    }
}
