import AppKit
import PlatformKit

struct MarkdownMathFenceCleanupOperation {
    let rect: NSRect
    let fill: NSColor
}

struct MarkdownMathFenceDrawItem {
    let range: NSRange
    let text: NSString
    let glyph: MarkdownMathFenceGlyph
    let rect: NSRect
    let sourceRect: NSRect
    let cleanupRect: NSRect
    let cleanupFill: NSColor
    let cleanupOperations: [MarkdownMathFenceCleanupOperation]
    let panelRect: NSRect?
    let panelBorder: NSColor?
}

extension MarkdownTextView {
    func drawMathFenceGlyphs(in dirtyRect: NSRect) {
        for item in mathFenceGlyphDrawRects(in: dirtyRect) {
            for cleanup in item.cleanupOperations {
                cleanup.fill.setFill()
                NSBezierPath(rect: cleanup.rect).fill()
            }
            if !item.cleanupOperations.isEmpty {
                if let panelRect = item.panelRect, let panelBorder = item.panelBorder {
                    panelBorder.setStroke()
                    let border = NSBezierPath(
                        roundedRect: panelRect,
                        xRadius: CornerRadius.panel,
                        yRadius: CornerRadius.panel
                    )
                    border.lineWidth = 1
                    border.stroke()
                }
            }
            item.text.draw(
                in: item.rect,
                withAttributes: [
                    .font: item.glyph.font,
                    .foregroundColor: item.glyph.color
                ]
            )
        }
    }

    func mathFenceGlyphDrawRects(in dirtyRect: NSRect = .infinite) -> [MarkdownMathFenceDrawItem] {
        guard let textStorage,
              let layoutManager,
              let textContainer else { return [] }

        let scanRect = dirtyRect.isInfinite
            ? dirtyRect
            : dirtyRect.insetBy(dx: 0, dy: -Self.codeBlockScanMargin)
        guard let range = visibleCharacterRange(for: scanRect) else { return [] }

        var panelsByOriginID: [Int: (rect: NSRect, fill: NSColor, border: NSColor)] = [:]
        for panel in codeBlockPanels(in: dirtyRect) {
            panelsByOriginID[panel.style.blockOriginID] = (panel.rect, panel.style.fill, panel.style.border)
        }

        struct Candidate {
            let range: NSRange
            let text: NSString
            let glyph: MarkdownMathFenceGlyph
            let rect: NSRect
            let sourceRect: NSRect
            let panel: (rect: NSRect, fill: NSColor, border: NSColor)
        }
        var candidates: [Candidate] = []
        textStorage.enumerateAttribute(.hiMarkdownMathFenceGlyph, in: range) { value, markerRange, _ in
            guard let glyph = value as? MarkdownMathFenceGlyph,
                  let glyphRange = renderableGlyphRange(forCharacterRange: markerRange),
                  let source = (textStorage.string as NSString).substring(with: markerRange) as NSString? else {
                return
            }

            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textContainerOrigin.x
            rect.origin.y += textContainerOrigin.y
            rect.size = source.size(withAttributes: [.font: glyph.font])
            let sourceRect = rect
            guard let panel = panelsByOriginID[glyph.blockOriginID] ?? mathFencePanel(
                forBlockOriginID: glyph.blockOriginID,
                near: sourceRect
            ) else {
                return
            }
            candidates.append(
                Candidate(
                    range: markerRange,
                    text: source,
                    glyph: glyph,
                    rect: rect,
                    sourceRect: sourceRect,
                    panel: panel
                )
            )
        }

        let sourceRectsByBlock = Dictionary(grouping: candidates, by: { $0.glyph.blockOriginID })
            .mapValues { $0.map(\.sourceRect) }

        var rects: [MarkdownMathFenceDrawItem] = []
        for candidate in candidates {
            var rect = candidate.rect
            let sourceRect = candidate.sourceRect
            var cleanupRect = sourceRect.insetBy(dx: -2, dy: -1)
            let panel = candidate.panel
            let panelRect = panel.rect
            let panelBorder = panel.border
            rect.origin.x = MarkdownActiveMathFenceGeometry.alignedColumnX(
                panelRect: panel.rect,
                sourceRects: sourceRectsByBlock[candidate.glyph.blockOriginID] ?? [sourceRect]
            )
            rect.origin.y = mathFenceGlyphY(
                role: candidate.glyph.role,
                proposedY: rect.origin.y,
                height: rect.height,
                panel: panel.rect
            )
            let alignedCleanup = rect.insetBy(dx: -2, dy: -1)
            let fullRowCleanup = NSRect(
                x: textContainerOrigin.x,
                y: alignedCleanup.minY,
                width: textContainer.size.width,
                height: alignedCleanup.height
            )
            let panelRowCleanup = NSRect(
                x: panel.rect.minX,
                y: alignedCleanup.minY,
                width: panel.rect.width,
                height: alignedCleanup.height
            )
            cleanupRect = cleanupRect.union(fullRowCleanup)
            let cleanupOperations = mathFenceCleanupOperations(
                sourceCleanup: sourceRect.insetBy(dx: -2, dy: -1),
                fullRowCleanup: fullRowCleanup,
                panelRowCleanup: panelRowCleanup,
                panelRect: panel.rect,
                canvasFill: mathFenceCanvasFill(),
                panelFill: panel.fill
            )
            let repaintRect = rect.union(cleanupRect)
            let dirtyTouchesSamePanel = panelRect.intersects(dirtyRect)
            guard dirtyRect.isInfinite
                || dirtyTouchesSamePanel
                || repaintRect.intersects(dirtyRect.insetBy(dx: -8, dy: -8)) else { continue }
            rects.append(
                MarkdownMathFenceDrawItem(
                    range: candidate.range,
                    text: candidate.text,
                    glyph: candidate.glyph,
                    rect: rect,
                    sourceRect: sourceRect,
                    cleanupRect: cleanupRect,
                    cleanupFill: panel.fill,
                    cleanupOperations: cleanupOperations,
                    panelRect: panelRect,
                    panelBorder: panelBorder
                )
            )
        }
        return rects
    }

    private func mathFenceCleanupOperations(
        sourceCleanup: NSRect,
        fullRowCleanup: NSRect,
        panelRowCleanup: NSRect,
        panelRect: NSRect,
        canvasFill: NSColor,
        panelFill: NSColor
    ) -> [MarkdownMathFenceCleanupOperation] {
        var operations: [MarkdownMathFenceCleanupOperation] = []
        operations.append(contentsOf: fullRowCleanup.subtracting(panelRect).map {
            MarkdownMathFenceCleanupOperation(rect: $0, fill: canvasFill)
        })
        let panelSourceCleanup = sourceCleanup.intersection(panelRect)
        if !panelSourceCleanup.isNull {
            operations.append(MarkdownMathFenceCleanupOperation(rect: panelSourceCleanup, fill: panelFill))
        }
        operations.append(contentsOf: sourceCleanup.subtracting(panelRect).map {
            MarkdownMathFenceCleanupOperation(rect: $0, fill: canvasFill)
        })
        operations.append(MarkdownMathFenceCleanupOperation(rect: panelRowCleanup, fill: panelFill))
        return operations
    }

    private func mathFenceCanvasFill() -> NSColor {
        markdownContainer?.renderSettings.palette.color(.background) ?? backgroundColor
    }

    private func mathFenceGlyphY(
        role _: MarkdownMathFenceGlyph.Role,
        proposedY: CGFloat,
        height: CGFloat,
        panel: NSRect
    ) -> CGFloat {
        let minY = panel.minY
        let maxY = panel.maxY - height
        guard maxY >= minY else { return proposedY }
        return min(max(proposedY, minY), maxY)
    }

    private func mathFencePanel(
        forBlockOriginID blockOriginID: Int,
        near sourceRect: NSRect
    ) -> (rect: NSRect, fill: NSColor, border: NSColor)? {
        guard let panel = codeBlockPanels(in: sourceRect).first(where: { $0.style.blockOriginID == blockOriginID })
        else {
            return nil
        }
        return (panel.rect, panel.style.fill, panel.style.border)
    }
}

private extension NSRect {
    func subtracting(_ cutout: NSRect) -> [NSRect] {
        let overlap = intersection(cutout)
        guard !overlap.isNull else { return [self].filter(\.isRenderableCleanupRect) }

        return [
            NSRect(x: minX, y: minY, width: width, height: overlap.minY - minY),
            NSRect(x: minX, y: overlap.maxY, width: width, height: maxY - overlap.maxY),
            NSRect(x: minX, y: overlap.minY, width: overlap.minX - minX, height: overlap.height),
            NSRect(x: overlap.maxX, y: overlap.minY, width: maxX - overlap.maxX, height: overlap.height)
        ].filter(\.isRenderableCleanupRect)
    }

    var isRenderableCleanupRect: Bool {
        !isNull && width > 0.5 && height > 0.5
    }
}
