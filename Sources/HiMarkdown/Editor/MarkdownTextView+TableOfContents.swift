import AppKit
import MarkdownRender

extension MarkdownTextView {
    typealias ContentsRow = (rect: NSRect, entry: MarkdownTOCEntry, carrierRange: NSRange, font: NSFont)

    /// Paints a rendered `[toc]` table of contents — a nested heading list — in the
    /// height reserved on its carrier line by `applyTableOfContents`. Each row is
    /// indented by heading level and drawn in the accent color; clicking the
    /// title scrolls to that heading (see `tableOfContentsHeadingLocation`).
    func drawTableOfContents(in dirtyRect: NSRect) {
        let titleColor = tableOfContentsPalette()?.color(.accent) ?? NSColor.linkColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        for item in tableOfContentsRowDrawItems(in: dirtyRect) {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: item.font,
                .foregroundColor: titleColor,
                .paragraphStyle: paragraph
            ]
            if item.rect == tableOfContentsHoverRect {
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            (item.entry.title as NSString).draw(in: item.rect, withAttributes: attributes)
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
        guard tableOfContentsPointerInWindow != nil || tableOfContentsHoverRect != nil else { return }
        let previousRect = tableOfContentsHoverRect
        let nextRect = tableOfContentsPointerInWindow.flatMap { windowPoint -> NSRect? in
            let point = convert(windowPoint, from: nil)
            guard ownsEditorPointer(at: point), markdownContainer?.isDeferringWidthTracking != true else { return nil }
            return tableOfContentsRow(at: point)?.rect
        }
        guard previousRect != nextRect else { return }
        tableOfContentsHoverRect = nextRect
        if let previousRect { setNeedsDisplay(previousRect.insetBy(dx: -2, dy: -2)) }
        if let nextRect { setNeedsDisplay(nextRect.insetBy(dx: -2, dy: -2)) }
        if let pointer = tableOfContentsPointerInWindow, window?.isKeyWindow == true {
            let point = convert(pointer, from: nil)
            if ownsEditorPointer(at: point), !setPointingHandIfNeeded(at: point, modifiers: NSEvent.modifierFlags) {
                NSCursor.iBeam.set()
            }
        }
    }

    /// Row rects (view coordinates) for every rendered `[toc]` row whose carrier is
    /// within `dirtyRect` (`.infinite` scans the whole document). The title's
    /// width bounds both the drawing and the link target in each row.
    ///
    /// The carrier line fragment reserves the full list independently of the
    /// text-sized insertion point. Use it for both painting and hit testing.
    func tableOfContentsRowDrawItems(in dirtyRect: NSRect = .infinite) -> [ContentsRow] {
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
            scanRange = visibleCharacterRange(for: band).map { NSIntersectionRange($0, fullRange) }
        }
        guard let scanRange, scanRange.length > 0 else { return [] }

        let bodySize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 16)
        var items: [ContentsRow] = []
        textStorage.enumerateAttribute(.hiMarkdownTableOfContents, in: scanRange) { value, charRange, _ in
            guard let glyph = value as? MarkdownTableOfContentsGlyph,
                  let carrierRect = tableOfContentsCarrierRect(carrierRange: charRange) else { return }
            let pad = max(0, carrierRect.height - glyph.rowHeight * CGFloat(glyph.entries.count)) / 2
            let baseX = carrierRect.minX + 2
            let top = carrierRect.minY + pad
            let indices: Range<Int>
            if dirtyRect.isInfinite {
                indices = glyph.entries.indices
            } else {
                let count = CGFloat(glyph.entries.count)
                let first = Int(min(count, max(0, ((dirtyRect.minY - top) / glyph.rowHeight).rounded(.down))))
                let end = Int(min(count, max(0, ((dirtyRect.maxY - top) / glyph.rowHeight).rounded(.up))))
                indices = first..<max(first, end)
            }
            for index in indices {
                let entry = glyph.entries[index]
                let x = baseX + CGFloat(max(0, entry.level - 1)) * glyph.indentPerLevel
                let y = top + CGFloat(index) * glyph.rowHeight
                let depth = CGFloat(min(3, max(0, entry.level - 1)))
                let size = max(bodySize - 1 - depth, bodySize * 0.65)
                let font = NSFont.systemFont(ofSize: size, weight: entry.level <= 1 ? .semibold : .regular)
                let titleWidth = ceil((entry.title as NSString).size(withAttributes: [.font: font]).width)
                let width = min(titleWidth, max(0, carrierRect.maxX - x))
                items.append((NSRect(x: x, y: y, width: width, height: glyph.rowHeight), entry, charRange, font))
            }
        }
        return items
    }

    /// The heading source location for a click at `point` (view coordinates) inside
    /// a rendered table of contents, or `nil` when the click is not on a TOC row.
    func tableOfContentsHeadingLocation(forClickAt point: NSPoint) -> Int? {
        tableOfContentsRow(at: point)?.entry.sourceLocation
    }

    func handleTableOfContentsClick(at point: NSPoint) -> Bool {
        guard let container = markdownContainer,
              textStorage?.editedMask.contains(.editedCharacters) != true,
              let hit = tableOfContentsRow(at: point) else { return false }
        var location = hit.entry.sourceLocation
        if container.lastRenderedTextVersion != container.textVersion {
            container.applyMarkdownRendering(preservingSelection: true)
            guard container.lastRenderedTextVersion == container.textVersion else { return true }
            layoutManager?.ensureLayout(forCharacterRange: hit.carrierRange)
            guard let current = tableOfContentsHeadingLocation(forClickAt: point) else { return true }
            location = current
        }
        container.navigateToHeading(NSRange(location: location, length: 0))
        return true
    }

    private func tableOfContentsRow(at point: NSPoint) -> ContentsRow? {
        let band = NSRect(x: textContainerOrigin.x, y: point.y, width: max(1, textContainer?.size.width ?? bounds.width), height: 1)
        return tableOfContentsRowDrawItems(in: band).first { $0.rect.contains(point) }
    }

    /// The reserved carrier-line rect (view coordinates) for a `[toc]` glyph,
    /// anchored to the line fragment so its height equals the reserved list height.
    private func tableOfContentsCarrierRect(carrierRange: NSRange) -> NSRect? {
        guard let layoutManager,
              let glyphRange = renderableGlyphRange(forCharacterRange: NSRange(location: carrierRange.location, length: 1)) else { return nil }
        var rect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        return rect
    }

    private func tableOfContentsPalette() -> ThemePalette? {
        markdownContainer?.renderSettings.palette
    }
}
