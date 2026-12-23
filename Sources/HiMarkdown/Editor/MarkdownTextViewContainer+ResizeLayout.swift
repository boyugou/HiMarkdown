import AppKit

extension MarkdownTextViewContainer {
    /// Performs the one-shot first in-window render on the next runloop turn.
    ///
    /// The scroll view's clip-view bounds and the document view's frame are not
    /// yet reconciled to the final geometry during the first `layout()` pass, so
    /// forcing glyph layout there keys off an empty/stale visible rect: TextKit
    /// generates no glyphs for the visible region and `super.draw` paints the
    /// canvas, block-panel overlays, and caret but no body text (the blank-on-
    /// open bug). Deferring one turn lets the scroll geometry settle, so the
    /// forced layout wraps and generates glyphs at the real column width. This
    /// mirrors the async render the resize path already relies on.
    func renderFirstInWindowPass() {
        let initialOrigin = scrollView.contentView.bounds.origin
        DispatchQueue.main.async { [weak self] in
            guard let self, window != nil else { return }
            let shouldCenterOnOpen = isActiveEditor && scrollView.contentView.bounds.origin == initialOrigin
            // Attach the spell-check layout delegate before the first forced
            // layout and draw. Assigning `layoutManager.delegate` invalidates
            // TextKit's cached glyph state; doing it lazily inside the first
            // `draw(_:)` dirtied layout after that pass had already chosen what
            // to paint. It only attaches on the in-window path, so headless
            // (never-drawn, width-0) edit behavior is unchanged.
            if textView.layoutManager?.delegate == nil {
                textView.layoutManager?.delegate = spellCheckLayoutDelegate
            }
            lastRenderedSnapshot = nil
            let readingPlace = pendingDocumentViewport
            applyMarkdownRendering(preservingSelection: true)
            forceVisibleTextLayout()
            // Resolve every block's horizontal metrics once at open. TextKit lays
            // out only the viewport on demand, so an off-screen code block's 56pt
            // line-number gutter (and blockquote/list indents) landed late — the
            // first time it scrolled into view its text jumped right by the gutter
            // width. A one-time full layout pins those positions from first paint;
            // it is paid only on open, never per keystroke.
            ensureFullDocumentLayout()
            refreshActiveTableCellLayout(previousSettings: renderSettings)
            // A heading jump can land before the queued initial pass. Restore
            // its destination after the delegate and full layout settle.
            if !revealPendingLinkedHeading() {
                if let readingPlace, readingPlace.version == textVersion {
                    // The full layout above can have moved the line again.
                    pendingDocumentViewport = readingPlace
                    restoreDocumentTabViewport()
                } else if let readingAnchor = currentWritingViewportAnchor() {
                    restoreModeViewportAnchor(readingAnchor)
                } else if shouldCenterOnOpen {
                    recenterCursorIfNeeded()
                }
            }
            invalidateVisibleEditorDisplay()
        }
    }

    /// Forces TextKit to lay out the whole document (not just the viewport), so
    /// horizontal paragraph metrics — code-block gutters, blockquote and list
    /// indents — are stable before a block is ever scrolled into view.
    func ensureFullDocumentLayout() {
        guard let layoutManager = textView.layoutManager,
              let length = textView.textStorage?.length, length > 0 else {
            return
        }
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: length))
    }

    /// A width or style change can invalidate the preceding visual rows.
    /// Materialize that prefix once when restoring a viewport anchor.
    func ensureLayoutThroughSourceLocation(_ location: Int) {
        let end = min(sourceTextStorage.length, location + 1)
        if end > 0 {
            textView.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: 0, length: end))
        }
    }

    struct TableCellViewportAnchor {
        weak var field: MarkdownTableCellField?
        let viewportOffset: CGFloat
        let revealsInsertionLine: Bool
    }

    func rememberTableCellViewport(revealingInsertionLine: Bool = true) {
        tableCellViewportRevision &+= 1
        guard let field = textView.activeTableCellField, let editor = field.currentEditor(),
              textView.window?.firstResponder === editor else {
            tableCellViewportAnchor = nil
            return
        }
        let clip = scrollView.contentView
        let cell = clip.convert(field.frame, from: textView)
        tableCellViewportAnchor = clip.bounds.intersects(cell)
            ? TableCellViewportAnchor(
                field: field,
                viewportOffset: cell.minY - clip.bounds.minY,
                revealsInsertionLine: revealingInsertionLine
            )
            : nil
    }

    /// Completes the one-shot TextKit width thaw after a resize burst.
    ///
    /// During split-view and window resize animations the text container is
    /// temporarily frozen so every intermediate frame does not force a full
    /// rewrap. The final frame still needs explicit cleanup: restore tracking,
    /// recompute the current editor inset, and ask AppKit to lay out/display
    /// the visible column immediately. Width tracking is only restored if the
    /// canvas isn't ALSO magnified (an astronomically rare race — a window
    /// resize and a trackpad pinch need different physical inputs — but
    /// resuming tracking here would otherwise fight
    /// `syncTextContainerWidthToMagnification`'s pin and let the wrap width
    /// snap back to the magnified clip view's shrunk bounds).
    func finalizeDeferredWidthTracking() {
        // An explicit layout pass can settle the width before its scheduled
        // callback. Retire that callback here and keep the editing position
        // through the final layout even if width tracking has already thawed.
        pendingTextContainerWidthRestore?.cancel()
        pendingTextContainerWidthRestore = nil
        let anchor = tableCellViewportAnchor
        isDeferringWidthTracking = false
        restoreTextContainerWidthTrackingIfNotMagnified(relayout: false)
        updateTextContainerInset()
        applyMarkdownRendering(preservingSelection: true)
        forceVisibleTextLayout()
        if let anchor {
            settleTableCellViewportAfterResize(anchor)
        }
        if textView.tableToolbar?.hasAnchor == true {
            textView.updateTableToolbar()
        }
        textView.refreshTableOfContentsHover()
        invalidateVisibleEditorDisplay()
        scrollView.contentView.setNeedsDisplay(scrollView.contentView.bounds)
    }

    private func settleTableCellViewportAfterResize(_ anchor: TableCellViewportAnchor) {
        guard let field = restoreTableCellViewport(anchor) else { return }
        let clip = scrollView.contentView
        let positioned = abs(
            clip.convert(field.frame, from: textView).minY - clip.bounds.minY - anchor.viewportOffset
        ) <=
            1
        if positioned, anchor.revealsInsertionLine {
            field.revealInsertionLine(in: textView)
        }

        // AppKit can settle the document frame and scroll origin separately.
        // Recheck after that layout, unless a user scroll or cell handoff
        // established a more recent position in the meantime.
        let settledAnchor = positioned ? tableCellViewportAnchor ?? anchor : anchor
        let revision = tableCellViewportRevision
        DispatchQueue.main.async { [weak self] in
            guard let self, !isDeferringWidthTracking, tableCellViewportRevision == revision,
                  let field = restoreTableCellViewport(settledAnchor) else { return }
            if !positioned, settledAnchor.revealsInsertionLine {
                field.revealInsertionLine(in: textView)
            }
        }
    }

    @discardableResult
    func restoreTableCellViewport(_ anchor: TableCellViewportAnchor) -> MarkdownTableCellField? {
        guard let field = anchor.field, textView.activeTableCellField === field,
              let editor = field.currentEditor(), textView.window?.firstResponder === editor else { return nil }
        let clip = scrollView.contentView
        var target = clip.bounds
        target.origin.y = clip.convert(field.frame, from: textView).minY - anchor.viewportOffset
        let origin = clip.constrainBoundsRect(target).origin
        if abs(origin.y - clip.bounds.minY) > 0.5 {
            clip.scroll(to: origin)
            scrollView.reflectScrolledClipView(clip)
        }
        return field
    }

    /// Forces just enough TextKit layout for the visible editor viewport.
    ///
    /// This deliberately uses the visible clip rect rather than asking for an
    /// all-document layout pass; long documents should not pay a full reflow
    /// cost at the end of a sidebar or window resize.
    func forceVisibleTextLayout() {
        guard let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return
        }

        let visibleViewRect = scrollView.contentView.bounds.isEmpty
            ? textView.visibleRect
            : scrollView.contentView.bounds
        _ = layoutManager.glyphRange(forBoundingRect: visibleTextContainerRect(for: visibleViewRect), in: textContainer)
    }

    func visibleTextContainerRect(for visibleViewRect: NSRect) -> NSRect {
        let origin = textView.textContainerOrigin
        return visibleViewRect.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    func invalidateVisibleEditorDisplay() {
        let visibleRect = textView.visibleRect.isEmpty ? textView.bounds : textView.visibleRect
        guard !visibleRect.isEmpty else { return }
        textView.setNeedsDisplay(visibleRect)
    }
}
