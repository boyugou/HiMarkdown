import AppKit

extension MarkdownTextView {
    /// Avoid custom cursor-rect geometry here. AppKit calls `resetCursorRects`
    /// during tracking-area and resize maintenance; forcing TextKit glyph or
    /// code-panel layout on that path makes window resizing visibly stall.
    /// Dynamic affordances are resolved in `cursorUpdate` instead.
    override func resetCursorRects() {
        super.resetCursorRects()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tableOfContentsTrackingArea == nil else { return }
        let tracking = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        )
        addTrackingArea(tracking)
        tableOfContentsTrackingArea = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === tableOfContentsTrackingArea { trackTableOfContentsPointer(event) }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        trackTableOfContentsPointer(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === tableOfContentsTrackingArea { updateTableOfContentsHover(windowPoint: nil) }
    }

    private func trackTableOfContentsPointer(_ event: NSEvent) {
        let wasHoveringContents = tableOfContentsHoverRect != nil
        updateTableOfContentsHover(windowPoint: event.locationInWindow)
        guard window?.isKeyWindow == true else { return }
        if tableOfContentsHoverRect != nil {
            NSCursor.pointingHand.set()
        } else if wasHoveringContents {
            cursorUpdate(with: event)
        }
    }

    /// Sets the pointing-hand cursor over click-to-act rendered glyphs (task
    /// checkboxes, code-block language labels) as the mouse moves. Cursor rects
    /// alone proved unreliable here: they can be built before the first layout,
    /// and `NSTextView` re-asserts the text I-beam over its content. Resolving
    /// the cursor live in `cursorUpdate` is independent of cursor-rect rebuild
    /// timing. Falls back to the text view's normal cursor everywhere else.
    override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if tableOfContentsHoverRect?.contains(point) == true || cachedPointIsOverClickableGlyph(point) {
            NSCursor.pointingHand.set()
        } else if event.modifierFlags.contains(.command), pointIsOverLinkTarget(point) {
            // Cmd-click opens links; with Command held the pointing hand makes
            // that discoverable. A plain hover keeps the I-beam (a plain click
            // places the caret, so the hand would promise the wrong action).
            NSCursor.pointingHand.set()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    /// Re-resolves the cursor when Command is pressed or released while the
    /// mouse rests over the text (no mouse move means no `cursorUpdate`).
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window, window.isKeyWindow else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        if event.modifierFlags.contains(.command), pointIsOverLinkTarget(point) {
            NSCursor.pointingHand.set()
        } else if tableOfContentsHoverRect?.contains(point) != true, !cachedPointIsOverClickableGlyph(point) {
            NSCursor.iBeam.set()
        }
    }

    private func pointIsOverLinkTarget(_ point: NSPoint) -> Bool {
        guard let container = markdownContainer else { return false }
        let characterIndex = characterIndexForInsertion(at: point)
        return container.linkActivationAvailable(at: characterIndex)
    }

    private func cachedPointIsOverClickableGlyph(_ point: NSPoint) -> Bool {
        let deferringWidthTracking = markdownContainer?.isDeferringWidthTracking == true
        let textVersion = markdownContainer?.textVersion ?? -1
        let selectionRanges = selectedRanges.map(\.rangeValue)
        if let cached = cursorAffordanceCache,
           cached.point == point,
           cached.visibleRect == visibleRect,
           cached.textVersion == textVersion,
           cached.selectionRanges == selectionRanges,
           cached.isDeferringWidthTracking == deferringWidthTracking {
            return cached.result
        }

        guard !deferringWidthTracking else {
            cursorAffordanceCache = (
                point: point,
                visibleRect: visibleRect,
                textVersion: textVersion,
                selectionRanges: selectionRanges,
                isDeferringWidthTracking: true,
                result: false
            )
            return false
        }

        let result = pointIsOverClickableGlyph(point, includeCodeLanguageLabels: true)
        cursorAffordanceCache = (
            point: point,
            visibleRect: visibleRect,
            textVersion: textVersion,
            selectionRanges: selectionRanges,
            isDeferringWidthTracking: deferringWidthTracking,
            result: result
        )
        return result
    }

    private func pointIsOverClickableGlyph(_ point: NSPoint, includeCodeLanguageLabels: Bool) -> Bool {
        if let textStorage, textStorage.length > 0, let range = visibleCharacterRange(for: visibleRect) {
            var hit = false
            textStorage.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: range) { value, markerRange, stop in
                guard value != nil, let rect = self.glyphRect(forCharacterRange: markerRange) else { return }
                if rect.contains(point) {
                    hit = true
                    stop.pointee = true
                }
            }
            if hit { return true }
        }
        // A rendered inline image is double-click-to-zoom and a rendered table
        // cell is click-to-edit; without a cursor change the I-beam gives no hint
        // either is interactive. `tableCellEditContext` is non-nil only over a
        // table cell and is gated by a cheap draw-rect test, so it stays cheap off
        // a table.
        if imagePreview(at: point) != nil { return true }
        if tableCellEditContext(at: point) != nil { return true }
        guard includeCodeLanguageLabels else { return false }
        return codeBlockPanels(in: visibleRect).contains { panel in
            languageZone(in: panel.rect, style: panel.style)?.contains(point) ?? false
        }
    }
}
