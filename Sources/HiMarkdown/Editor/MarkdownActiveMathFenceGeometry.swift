import AppKit

enum MarkdownActiveMathFenceGeometry {
    static func alignedColumnX(panelRect: NSRect, sourceRects _: [NSRect]) -> CGFloat {
        panelRect.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset
    }
}
