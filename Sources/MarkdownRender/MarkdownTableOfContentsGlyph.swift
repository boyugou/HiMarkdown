import MarkdownCore
import PlatformKit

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
    /// A title and its place in the list. A long title takes several lines.
    public struct Row {
        public let entry: MarkdownTOCEntry
        public let font: PlatformFont
        public let frame: CGRect
        public let wraps: Bool
        public let startsAtRight: Bool

        public func titleAttributes(color: PlatformColor) -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = startsAtRight ? .right : .left
            paragraph.baseWritingDirection = startsAtRight ? .rightToLeft : .leftToRight
            return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        }
    }

    public let entries: [MarkdownTOCEntry]
    public let rows: [Row]
    public let drawSize: CGSize

    init(entries: [MarkdownTOCEntry], width: CGFloat, bodySize: CGFloat) {
        let singleRowHeight = bodySize * 1.55
        let padding = bodySize * 0.6
        var y = padding
        rows = entries.map { entry in
            let depth = CGFloat(min(3, max(0, entry.level - 1)))
            // Deeper levels are slightly smaller so the hierarchy reads. The
            // floor follows the body size so deep rows still grow with zoom.
            let font = PlatformFont.systemFont(
                ofSize: max(bodySize - 1 - depth, bodySize * 0.65), weight: entry.level <= 1 ? .semibold : .regular
            )
            let x = 2 + CGFloat(max(0, entry.level - 1)) * 16
            let available = max(bodySize * 4, width - x)
            let extra = Self.wrappedHeight(of: entry.title, font: font, width: available)
            // The list has the width of the column. Its rows step in from the side where they start.
            let startsAtRight = MarkdownWritingDirection.startsAtRight(entry.title)
            let left = startsAtRight ? width - x - available : x
            let frame = CGRect(x: left, y: y, width: available, height: singleRowHeight + extra)
            y = frame.maxY
            return Row(entry: entry, font: font, frame: frame, wraps: extra > 0, startsAtRight: startsAtRight)
        }
        self.entries = entries
        drawSize = CGSize(width: width, height: y + padding)
    }

    /// Height beyond the first line, or zero when the title fits on it.
    private static func wrappedHeight(of title: String, font: PlatformFont, width: CGFloat) -> CGFloat {
        // No glyph is wider than this. Most titles are short enough to skip
        // the measurement, which keeps typing fast in a long document.
        guard CGFloat(title.utf16.count) * font.pointSize * 1.5 > width else { return 0 }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let line = (title as NSString).size(withAttributes: attributes)
        guard line.width > width else { return 0 }
        let wrapped = (title as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil
        )
        return max(0, ceil(wrapped.height - line.height))
    }

    /// Rows that touch a vertical band, measured from the top of the list.
    public func rows(from top: CGFloat, to bottom: CGFloat) -> ArraySlice<Row> {
        var low = 0
        var high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if rows[middle].frame.maxY <= top { low = middle + 1 } else { high = middle }
        }
        let end = rows[low...].firstIndex { $0.frame.minY >= bottom } ?? rows.count
        return rows[low..<end]
    }
}

public extension NSAttributedString.Key {
    /// A `MarkdownTableOfContentsGlyph` installed on a `[toc]` carrier character.
    static let hiMarkdownTableOfContents = NSAttributedString.Key("HiMarkdownTableOfContents")
}

public extension MarkdownAttributeRenderer {
    /// Collects the document's ATX/setext headings in source order as TOC entries.
    /// Titles show the words of the heading without its markup. H1s are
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
            let title = MarkdownInlineText.visible(in: ns.substring(with: titleRange))
                .trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            entries.append(MarkdownTOCEntry(level: level, title: title, sourceLocation: block.sourceRange.location))
        }
        return entries
    }
}
