import PlatformKit
import MarkdownCore

/// One entry in a rendered `[toc]` table of contents: a heading's level, its
/// title text, and the source location to scroll to when the row is clicked.
public struct MarkdownTOCEntry: Equatable {
    public let level: Int
    public let title: String
    public let sourceLocation: Int

    public init(level: Int, title: String, sourceLocation: Int) {
        self.level = level
        self.title = title
        self.sourceLocation = sourceLocation
    }
}

/// Carries the rendered table-of-contents list installed over a `[toc]` line.
/// The text view reserves the carrier line's height for `drawSize` and paints the
/// nested heading list (see `drawTableOfContents`); a click on a row scrolls to
/// the heading's `sourceLocation`.
public final class MarkdownTableOfContentsGlyph: NSObject {
    public let entries: [MarkdownTOCEntry]
    public let drawSize: CGSize
    public let rowHeight: CGFloat
    public let indentPerLevel: CGFloat

    public init(entries: [MarkdownTOCEntry], drawSize: CGSize, rowHeight: CGFloat, indentPerLevel: CGFloat) {
        self.entries = entries
        self.drawSize = drawSize
        self.rowHeight = rowHeight
        self.indentPerLevel = indentPerLevel
    }
}

public extension NSAttributedString.Key {
    /// A `MarkdownTableOfContentsGlyph` installed on a `[toc]` carrier character.
    static let hiMarkdownTableOfContents = NSAttributedString.Key("HiMarkdownTableOfContents")
}

public extension MarkdownAttributeRenderer {
    /// Collects the document's ATX/setext headings in source order as TOC entries,
    /// normalizing each title (markup stripped, trailing ATX `#` removed). H1s are
    /// included; callers that prefer a deeper-only contents can filter by level.
    func tableOfContentsEntries(in document: ParsedMarkdown) -> [MarkdownTOCEntry] {
        let ns = document.source as NSString
        var entries: [MarkdownTOCEntry] = []
        for block in document.blocks.sorted(by: { $0.sourceRange.location < $1.sourceRange.location }) {
            guard case .heading(let level) = block.kind else { continue }
            // contentRange spans the heading TEXT for both ATX and setext: the
            // parser strips the leading `###` / the trailing setext underline and
            // any space-preceded closing ATX run. The earlier [markupEnd, lineEnd]
            // slice put titleStart at the END of a setext block (markupRange is
            // the underline), yielding an empty title that dropped every setext
            // heading from the inline `[toc]` while the outline/export kept them.
            let titleRange = block.contentRange
            guard NSMaxRange(titleRange) <= ns.length else { continue }
            let title = ns.substring(with: titleRange).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            entries.append(MarkdownTOCEntry(level: level, title: title, sourceLocation: block.sourceRange.location))
        }
        return entries
    }
}
