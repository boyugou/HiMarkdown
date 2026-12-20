import AppKit

extension MarkdownTextView {
    /// Avoid custom cursor-rect geometry here. AppKit calls `resetCursorRects`
    /// during tracking-area and resize maintenance; forcing TextKit glyph or
    /// code-panel layout on that path makes window resizing visibly stall.
    /// Dynamic affordances are resolved in `cursorUpdate` instead.
    override func resetCursorRects() {
        super.resetCursorRects()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        }
        clearTableOfContentsPointer()
        if window !== newWindow { dismissLinkEditor() }
        if let newWindow {
            NotificationCenter.default.addObserver(
                self, selector: #selector(contentsWindowDidResignKey(_:)),
                name: NSWindow.didResignKeyNotification, object: newWindow
            )
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func contentsWindowDidResignKey(_ notification: Notification) {
        clearTableOfContentsPointer()
    }

    private func clearTableOfContentsPointer() {
        updateTableOfContentsHover(windowPoint: nil)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tableOfContentsTrackingArea == nil else { return }
        let tracking = NSTrackingArea(
            rect: .zero, options: [
                .inVisibleRect,
                .activeInKeyWindow,
                .mouseMoved,
                .mouseEnteredAndExited,
                .cursorUpdate
            ],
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
        if event.trackingArea === tableOfContentsTrackingArea { clearTableOfContentsPointer() }
    }

    private func trackTableOfContentsPointer(_ event: NSEvent) {
        let wasOverContents = tableOfContentsPointerTarget != nil
        updateTableOfContentsHover(windowPoint: event.locationInWindow)
        guard window?.isKeyWindow == true else { return }
        if wasOverContents || tableOfContentsPointerTarget != nil {
            cursorUpdate(with: event)
        }
    }

    /// Resolve the cursor against the current rendered geometry. AppKit can
    /// build cursor rects before layout and reassert the I-beam over the contents
    /// block. Outside interactive glyphs and the contents, use the native cursor.
    override func cursorUpdate(with event: NSEvent) {
        // AppKit can refresh the cursor on entering the editor before sending a
        // movement event. Resolve the entry there too, using the same link hit.
        if event.type == .cursorUpdate, tableOfContentsPointerInWindow != event.locationInWindow {
            updateTableOfContentsHover(windowPoint: event.locationInWindow)
        }
        let point = convert(event.locationInWindow, from: nil)
        // This tracking area also covers child controls. Let the cell field
        // editor and toolbar keep their own native cursors.
        guard ownsEditorPointer(at: point) else { return }
        if !setEditorCursorIfNeeded(at: point, modifiers: event.modifierFlags) {
            super.cursorUpdate(with: event)
        }
    }

    func ownsEditorPointer(at point: NSPoint) -> Bool {
        visibleRect.contains(point) && hitTest(convert(point, to: superview)) === self
    }

    func setEditorCursorIfNeeded(at point: NSPoint, modifiers: NSEvent.ModifierFlags) -> Bool {
        if let target = tableOfContentsPointerTarget {
            switch target {
            case .padding: NSCursor.arrow.set()
            case .link: NSCursor.pointingHand.set()
            }
            return true
        }
        // A plain hover on an ordinary link keeps the I-beam, because plain
        // click places the caret. Command-click opens the link.
        guard cachedPointIsOverClickableGlyph(point)
            || (modifiers.contains(.command) && pointIsOverLinkTarget(point)) else { return false }
        NSCursor.pointingHand.set()
        return true
    }

    /// Re-resolves the cursor when Command is pressed or released while the
    /// mouse rests over the text (no mouse move means no `cursorUpdate`).
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window, window.isKeyWindow else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard ownsEditorPointer(at: point) else { return }
        if tableOfContentsPointerInWindow != event.locationInWindow {
            updateTableOfContentsHover(windowPoint: event.locationInWindow)
        }
        if !setEditorCursorIfNeeded(at: point, modifiers: event.modifierFlags) {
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
        if checkboxLocation(at: point) != nil { return true }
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
