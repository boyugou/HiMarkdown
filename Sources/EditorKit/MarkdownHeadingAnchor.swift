import Foundation
import MarkdownCore

/// Resolves intra-document heading anchor links (`[text](#some-heading)`) to a
/// source location, so clicking one jumps to the heading.
///
/// Slugs follow the common rule: lowercase the heading text, drop
/// characters that are not letters, digits, spaces, or hyphens, then turn
/// runs of spaces into single hyphens. Duplicate slugs get `-1`, `-2`, … in
/// document order.
public enum MarkdownHeadingAnchor {
    /// The source location (UTF-16 offset) of the heading whose slug matches
    /// `destination`'s `#fragment`, or nil when `destination` is not a pure
    /// fragment link or no heading matches.
    public static func headingLocation(forDestination destination: String, in source: String) -> Int? {
        headingLocation(forDestination: destination, in: MarkdownParser().parse(source), source: source)
    }

    public static func headingLocation(
        forDestination destination: String,
        in document: ParsedMarkdown,
        source: String
    ) -> Int? {
        heading(forDestination: destination, in: document, source: source)?.sourceRange.location
    }

    public static func heading(
        forDestination destination: String,
        in document: ParsedMarkdown,
        source: String
    ) -> MarkdownBlock? {
        guard destination.hasPrefix("#") else { return nil }
        let encoded = String(destination.dropFirst())
        let fragment = (encoded.removingPercentEncoding ?? encoded).lowercased()
        guard !fragment.isEmpty else { return nil }

        let ns = source as NSString
        // Iterate every heading block in document order through the shared
        // collision-aware assigner — the SAME path the HTML/EPUB exporter uses
        // (`assignHeadingSlugs`) — so the editor and exporter assign identical
        // slugs and a `#fragment` click lands where the exported link points.
        var assigned: Set<String> = []
        for block in document.blocks {
            guard case .heading = block.kind else { continue }
            let range = block.contentRange.location != NSNotFound && block.contentRange.length > 0
                ? block.contentRange
                : block.sourceRange
            let text = (range.location != NSNotFound && NSMaxRange(range) <= ns.length)
                ? ns.substring(with: range)
                : ""
            let slug = MarkdownHeadingSlug.uniqueAnchorSlug(forHeadingText: text, assigned: &assigned)
            if slug == fragment, block.sourceRange.location != NSNotFound {
                return block
            }
        }
        return nil
    }

    /// Slug for a heading's (already markup-stripped) text.
    /// Delegates to the shared `MarkdownHeadingSlug` so the editor and the HTML
    /// exporter never disagree on a heading's identity.
    public static func slug(for headingText: String) -> String {
        MarkdownHeadingSlug.slug(for: headingText)
    }
}
