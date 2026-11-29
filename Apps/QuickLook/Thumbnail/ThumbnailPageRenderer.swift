import AppKit
import MarkdownExport

/// Renders the synthetic document-page thumbnail (title + dimmed body lines on a
/// rounded white card) from the rectangles `QuickLookThumbnailLayout` computes.
///
/// Drawing goes into a self-owned image locked with `lockFocusFlipped(true)`,
/// which establishes a top-left origin with upright text so the layout's
/// top-down rectangles map directly. Compositing that finished image into the
/// Quick Look context then reads correctly regardless of that context's own flip
/// state.
enum ThumbnailPageRenderer {
    /// Brand accent (indigo), matching the app's `AccentColor`.
    private static let accent = NSColor(red: 0.36, green: 0.35, blue: 0.83, alpha: 1)

    static func image(content: QuickLookThumbnailContent, layout: QuickLookThumbnailLayout, size: CGSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocusFlipped(true)
        drawPageCard(layout)
        accent.setFill()
        roundedRect(layout.accentRuleRect, radius: layout.accentRuleRect.height / 2).fill()
        drawTitle(content.title, in: layout)
        drawBodyLines(content.bodyLines, in: layout)
        image.unlockFocus()
        return image
    }

    private static func drawPageCard(_ layout: QuickLookThumbnailLayout) {
        // The card floats on a transparent backdrop so Finder composites the
        // rounded corners over its own background.
        let card = roundedRect(layout.pageRect, radius: layout.cornerRadius)
        NSColor.white.setFill()
        card.fill()
        NSColor(white: 0.85, alpha: 1).setStroke()
        card.lineWidth = max(layout.pageRect.width * 0.004, 0.5)
        card.stroke()
    }

    private static func drawTitle(_ title: String, in layout: QuickLookThumbnailLayout) {
        guard !title.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: layout.titleFontSize, weight: .semibold),
            .foregroundColor: NSColor(white: 0.12, alpha: 1),
            .paragraphStyle: truncatingParagraphStyle()
        ]
        (title as NSString).draw(in: layout.titleRect, withAttributes: attrs)
    }

    private static func drawBodyLines(_ lines: [String], in layout: QuickLookThumbnailLayout) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: layout.bodyFontSize, weight: .regular),
            .foregroundColor: NSColor(white: 0.45, alpha: 1),
            .paragraphStyle: truncatingParagraphStyle()
        ]
        for (index, rect) in layout.bodyLineRects.enumerated() where index < lines.count {
            (lines[index] as NSString).draw(in: rect, withAttributes: attrs)
        }
    }

    private static func truncatingParagraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }

    private static func roundedRect(_ rect: CGRect, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }
}
