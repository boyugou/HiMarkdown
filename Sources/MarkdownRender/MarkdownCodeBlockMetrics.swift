import MarkdownCore
import PlatformKit

/// Where blocks drawn as objects sit in the text column.
public enum MarkdownBlockMetrics {
    /// Space between the column's edge and a table, panel, callout or quote bar.
    /// These share the edge that paragraphs and headings start from.
    public static let columnMargin: CGFloat = 0

    /// The band a drawn block reserves in its line. The line fragment also holds
    /// the space above and below the block. The used rect cannot tell them apart:
    /// on the Mac it is only as tall as the caret.
    public static func reservedBand(
        in line: CGRect, style: NSParagraphStyle?, allowsTrailingCaret: Bool = false
    ) -> CGRect {
        guard let style, style.minimumLineHeight > 0 else { return line }
        // A terminal rule or table of contents may share a fragment with a
        // writing line. Its drawing and hit targets stay at the original top.
        var bottom = line.maxY - style.paragraphSpacing
        if allowsTrailingCaret {
            bottom = min(bottom, line.minY + style.paragraphSpacingBefore + style.minimumLineHeight)
        }
        let height = min(style.minimumLineHeight, max(0, bottom - line.minY))
        return CGRect(x: line.minX, y: bottom - height, width: line.width, height: height)
    }
}

public enum MarkdownCodeBlockMetrics {
    public static let sourceHorizontalInset: CGFloat = MarkdownBlockMetrics.columnMargin + 16
    public static let activeMathSourceInnerInset: CGFloat = 32
    public static let activeMathFenceGlyphInset: CGFloat = activeMathSourceInnerInset
    public static let activeMathSourceHorizontalInset: CGFloat = MarkdownBlockMetrics
        .columnMargin + activeMathSourceInnerInset
}
