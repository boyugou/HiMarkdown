import AppKit

enum MarkdownActiveMathPreviewGeometry {
    static func previewEdges(
        panelRect: NSRect,
        fallback: (left: CGFloat, right: CGFloat)
    ) -> (left: CGFloat, right: CGFloat) {
        let left = panelRect.minX + MarkdownCodeBlockMetrics.activeMathSourceInnerInset
        let right = panelRect.maxX - MarkdownCodeBlockMetrics.activeMathSourceInnerInset
        guard right > left else { return fallback }
        return (left, right)
    }

    static func separatorY(panelRect: NSRect, closingFenceRect: NSRect) -> CGFloat {
        max(panelRect.maxY + 8, closingFenceRect.maxY + 6).rounded() + 0.5
    }
}
