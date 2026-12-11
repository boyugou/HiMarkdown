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

    static func imageRect(
        for size: NSSize,
        separatorY: CGFloat,
        edges: (left: CGFloat, right: CGFloat)
    ) -> NSRect? {
        let availableWidth = edges.right - edges.left
        guard availableWidth > 0, size.width > 0, size.height > 0 else { return nil }
        let width = min(size.width, availableWidth)
        let height = size.height * (width / size.width)
        return NSRect(
            x: edges.left + (availableWidth - width) / 2,
            y: separatorY + 10,
            width: width,
            height: height
        )
    }
}
