import Foundation
import MarkdownCore
import EditorKit

extension MarkdownHTMLExporter {
    /// A unique slug for every heading block, keyed by its `sourceRange`
    /// location. Repeated slugs get a `-1`, `-2`, … suffix; an empty slug
    /// (heading with no alphanumerics) becomes `section`.
    static func assignHeadingSlugs(blocks: [MarkdownBlock], renderer: Renderer) -> [Int: String] {
        var result: [Int: String] = [:]
        // The shared collision-aware assigner (also used by in-editor anchor
        // resolution, so the two never disagree) checks the FINAL assigned set,
        // not a per-base counter: with headings "Setup 1", "Setup", "Setup" a
        // counter would hand the second "Setup" the suffix `-1` — colliding with
        // the literal "Setup 1" heading's slug.
        var assigned: Set<String> = []
        for block in blocks {
            guard case .heading = block.kind else { continue }
            // Slug from the heading's display text — link/image URLs stripped so
            // `## See [docs](url)` slugs as `see-docs`, empty → `section`.
            let slug = MarkdownHeadingSlug.uniqueAnchorSlug(
                forHeadingText: renderer.safeSubstring(block.contentRange), assigned: &assigned
            )
            result[block.sourceRange.location] = slug
        }
        return result
    }

    /// A nested `<nav class="toc">` of links to the document's headings, indented
    /// by heading level. Empty when the document has no headings. Each entry's
    /// label is the heading's rendered inline content.
    static func tableOfContents(blocks: [MarkdownBlock], slugs: [Int: String], renderer: Renderer) -> String {
        let headings = blocks.compactMap { block -> (level: Int, slug: String, label: String)? in
            guard case let .heading(level) = block.kind,
                  let slug = slugs[block.sourceRange.location] else { return nil }
            // TOC entries are themselves `<a>` elements; render the heading
            // label with `suppressLinks` so a link inside the heading does not
            // produce an invalid nested anchor.
            let label = MarkdownHTMLExporter.renderInlineMarkdown(
                renderer.safeSubstring(block.contentRange),
                syntaxOptions: renderer.syntaxOptions,
                suppressLinks: true,
                definedFootnoteLabels: renderer.definedFootnoteLabels
            )
            return (max(1, min(6, level)), slug, label)
        }
        guard let baseLevel = headings.map(\.level).min() else { return "" }

        var html = "<nav class=\"toc\">"
        var openDepths: [Int] = []
        for heading in headings {
            let depth = heading.level - baseLevel
            while let top = openDepths.last, top > depth {
                html += "</li></ul>"
                openDepths.removeLast()
            }
            if let top = openDepths.last, top == depth {
                html += "</li>"
            } else {
                html += "<ul>"
                openDepths.append(depth)
            }
            html += "<li><a href=\"#\(heading.slug)\">\(heading.label)</a>"
        }
        while !openDepths.isEmpty {
            html += "</li></ul>"
            openDepths.removeLast()
        }
        return html + "</nav>"
    }
}
