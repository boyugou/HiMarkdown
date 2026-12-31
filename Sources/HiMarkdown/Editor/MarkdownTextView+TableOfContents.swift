import AppKit
import MarkdownRender

extension MarkdownTextView {
    typealias ContentsRow = (rect: NSRect, row: MarkdownTableOfContentsGlyph.Row)

    enum ContentsPointerTarget: Equatable {
        case padding
        case link(NSRect)

        var linkRect: NSRect? {
            guard case .link(let rect) = self else { return nil }
            return rect
        }
    }

    private struct ContentsLayout {
        let rect: NSRect
        let glyph: MarkdownTableOfContentsGlyph
        let carrierRange: NSRange

        func rows(in dirtyRect: NSRect) -> [ContentsRow] {
            let top = rect.minY + max(0, rect.height - glyph.drawSize.height) / 2
            let rows = dirtyRect.isInfinite
                ? glyph.rows[...]
                : glyph.rows(from: dirtyRect.minY - top, to: dirtyRect.maxY - top)
            return rows.map { row in
                // Only the words are a link. The space after them is not.
                let title = (row.entry.title as NSString).size(withAttributes: [.font: row.font]).width
                let width = row.wraps ? row.frame.width : min(ceil(title), row.frame.width)
                let x = row.startsAtRight ? row.frame.maxX - width : row.frame.minX
                return (
                    NSRect(x: rect.minX + x, y: top + row.frame.minY, width: width, height: row.frame.height), row
                )
            }
        }
    }

    var tableOfContentsHoverRect: NSRect? { tableOfContentsPointerTarget?.linkRect }

    /// Paints a rendered `[toc]` table of contents — a nested heading list — in the
    /// height reserved on its carrier line by `applyTableOfContents`. Each row is
    /// indented by heading level and drawn in the accent color; clicking the
    /// title scrolls to that heading (see `tableOfContentsHeadingLocation`).
    func drawTableOfContents(in dirtyRect: NSRect) {
        let titleColor = tableOfContentsPalette()?.color(.accent) ?? NSColor.linkColor
        for layout in tableOfContentsLayouts(in: dirtyRect) {
            withStrength(ofTextAt: layout.carrierRange.location) {
                for item in layout.rows(in: dirtyRect) {
                    var attributes = item.row.titleAttributes(color: titleColor)
                    if item.rect == tableOfContentsHoverRect {
                        attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    (item.row.entry.title as NSString).draw(in: item.rect, withAttributes: attributes)
                }
            }
        }
    }

    func updateTableOfContentsHover(windowPoint: NSPoint?) {
        tableOfContentsPointerInWindow = windowPoint
        refreshTableOfContentsHover()
    }

    /// Attribute edits can leave the text view's visible geometry unsettled
    /// until the current render finishes. Check once after the completed render.
    func scheduleTableOfContentsHoverRefresh() {
        guard tableOfContentsPointerInWindow != nil, !tableOfContentsHoverRefreshPending else { return }
        tableOfContentsHoverRefreshPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            tableOfContentsHoverRefreshPending = false
            refreshTableOfContentsHover()
        }
    }

    /// Re-evaluate under a stationary pointer after scrolling or reflow.
    func refreshTableOfContentsHover() {
        let previousTarget = tableOfContentsPointerTarget
        let nextTarget = tableOfContentsPointerInWindow.flatMap { windowPoint -> ContentsPointerTarget? in
            let point = convert(windowPoint, from: nil)
            guard ownsEditorPointer(at: point), markdownContainer?.isDeferringWidthTracking != true,
                  let hit = tableOfContentsHit(at: point) else { return nil }
            return hit.row.map { .link($0.rect) } ?? .padding
        }
        guard previousTarget != nextTarget else { return }
        tableOfContentsPointerTarget = nextTarget
        if let previousRect = previousTarget?.linkRect { setNeedsDisplay(previousRect.insetBy(dx: -2, dy: -2)) }
        if let nextRect = nextTarget?.linkRect { setNeedsDisplay(nextRect.insetBy(dx: -2, dy: -2)) }
        if let pointer = tableOfContentsPointerInWindow, window?.isKeyWindow == true {
            let point = convert(pointer, from: nil)
            if ownsEditorPointer(at: point), !setEditorCursorIfNeeded(at: point, modifiers: NSEvent.modifierFlags) {
                NSCursor.iBeam.set()
            }
        }
    }

    /// Use the same carrier line and title bounds for paint and pointer events.
    func tableOfContentsRowDrawItems(in dirtyRect: NSRect = .infinite) -> [ContentsRow] {
        tableOfContentsLayouts(in: dirtyRect).flatMap { $0.rows(in: dirtyRect) }
    }

    private func tableOfContentsLayouts(in dirtyRect: NSRect) -> [ContentsLayout] {
        guard let textStorage, textStorage.length > 0 else { return [] }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let scanRange: NSRange?
        if dirtyRect.isInfinite {
            scanRange = fullRange
        } else {
            // Hover redraws only the title. A deeply indented title's dirty
            // rect can entirely miss the hidden carrier at the column's edge.
            let left = min(dirtyRect.minX, textContainerOrigin.x)
            let right = max(dirtyRect.maxX, textContainerOrigin.x + (textContainer?.size.width ?? bounds.width))
            let band = NSRect(x: left, y: dirtyRect.minY, width: right - left, height: dirtyRect.height)
            scanRange = visibleCharacterRange(for: band)
        }
        guard let scanRange, scanRange.length > 0 else { return [] }

        var layouts: [ContentsLayout] = []
        textStorage.enumerateAttribute(.hiMarkdownTableOfContents, in: scanRange) { value, charRange, _ in
            guard let glyph = value as? MarkdownTableOfContentsGlyph,
                  let rect = tableOfContentsCarrierRect(carrierRange: charRange) else { return }
            layouts.append(ContentsLayout(rect: rect, glyph: glyph, carrierRange: charRange))
        }
        return layouts
    }

    func tableOfContentsHeadingLocation(forClickAt point: NSPoint) -> Int? {
        tableOfContentsHit(at: point)?.row?.row.entry.sourceLocation
    }

    /// Blank space belongs to the generated block too. It must not fall
    /// through to TextKit's nearest insertion point at the hidden directive.
    func handleTableOfContentsClick(at point: NSPoint, followsLinks: Bool = true) -> Bool {
        guard let container = markdownContainer,
              textStorage?.editedMask.contains(.editedCharacters) != true,
              let hit = tableOfContentsHit(at: point) else { return false }
        guard followsLinks, let row = hit.row else { return true }

        var location = row.row.entry.sourceLocation
        if container.lastRenderedTextVersion != container.textVersion {
            container.applyMarkdownRendering(preservingSelection: true)
            guard container.lastRenderedTextVersion == container.textVersion else { return true }
            layoutManager?.ensureLayout(forCharacterRange: hit.layout.carrierRange)
            guard let current = tableOfContentsHeadingLocation(forClickAt: point) else { return true }
            location = current
        }
        container.navigateToHeading(NSRange(location: location, length: 0))
        return true
    }

    func isOverRenderedTableOfContents(at point: NSPoint) -> Bool {
        tableOfContentsLayout(at: point) != nil
    }

    private func tableOfContentsHit(at point: NSPoint) -> (layout: ContentsLayout, row: ContentsRow?)? {
        guard let layout = tableOfContentsLayout(at: point) else { return nil }
        let band = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        return (layout, layout.rows(in: band).first { $0.rect.contains(point) })
    }

    private func tableOfContentsLayout(at point: NSPoint) -> ContentsLayout? {
        guard bounds.contains(point) else { return nil }
        let band = NSRect(x: textContainerOrigin.x, y: point.y, width: 1, height: 1)
        // TextKit's nearest insertion point snaps across the column margins,
        // so those margins share the generated block's non-editable behavior.
        return tableOfContentsLayouts(in: band).first { point.y >= $0.rect.minY && point.y < $0.rect.maxY }
    }

    /// The reserved carrier-line rect (view coordinates) for a `[toc]` glyph,
    /// as wide as the column and as tall as the reserved list.
    private func tableOfContentsCarrierRect(carrierRange: NSRange) -> NSRect? {
        guard let layoutManager,
              let glyphRange = renderableGlyphRange(forCharacterRange: NSRange(
                  location: carrierRange.location,
                  length: 1
              )) else { return nil }
        let style = textStorage?.attribute(
            .paragraphStyle, at: carrierRange.location, effectiveRange: nil
        ) as? NSParagraphStyle
        return MarkdownBlockMetrics.reservedBand(
            in: layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil),
            style: style, allowsTrailingCaret: true
        ).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    private func tableOfContentsPalette() -> ThemePalette? {
        markdownContainer?.renderSettings.palette
    }
}
