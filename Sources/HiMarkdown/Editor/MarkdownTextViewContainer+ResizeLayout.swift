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
            let viewportMoved = scrollView.contentView.bounds.origin != initialOrigin
            let shouldCenterOnOpen = isActiveEditor && !viewportMoved
            let readingAnchor = viewportMoved ? captureModeViewportAnchor() : nil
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
            // A heading jump or scroll can land before the queued initial pass.
            // Restore its position after the delegate and full layout settle.
            if let readingAnchor = currentHeadingViewportAnchor() ?? readingAnchor {
                restoreModeViewportAnchor(readingAnchor)
            } else if shouldCenterOnOpen {
                recenterCursorIfNeeded()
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
        let field = textView.activeTableCellField
        let viewport = textView.visibleRect
        let cellOffset: CGFloat?
        if let field, let editor = field.currentEditor(), textView.window?.firstResponder === editor,
           viewport.intersects(field.frame) {
            cellOffset = field.frame.minY - viewport.minY
        } else {
            cellOffset = nil
        }

        isDeferringWidthTracking = false
        restoreTextContainerWidthTrackingIfNotMagnified(relayout: false)
        updateTextContainerInset()
        applyMarkdownRendering(preservingSelection: true)
        forceVisibleTextLayout()
        if let field, let cellOffset, textView.activeTableCellField === field {
            // Rewrapping the rows above can move this cell by several screens.
            // Keep the visible cell at its prior offset, then reveal its caret.
            let clip = scrollView.contentView
            let y = field.frame.minY - cellOffset
            if abs(y - clip.bounds.minY) > 0.5 {
                clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
                scrollView.reflectScrolledClipView(clip)
            }
            field.revealInsertionLine(in: textView)
        }
        if let toolbar = textView.tableToolbar, !toolbar.isHidden {
            textView.updateTableToolbar()
        }
        textView.refreshTableOfContentsHover()
        invalidateVisibleEditorDisplay()
        scrollView.contentView.setNeedsDisplay(scrollView.contentView.bounds)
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
