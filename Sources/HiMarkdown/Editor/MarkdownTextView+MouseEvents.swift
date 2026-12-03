import AppKit

extension MarkdownTextView {
    override func mouseDown(with event: NSEvent) {
        cancelPendingTableCellOpen()
        // Most branches below handle the click themselves and never reach `super`,
        // which is where AppKit lets the input method commit its composition.
        markdownContainer?.commitInputMethodComposition()

        let point = convert(event.locationInWindow, from: nil)
        let unmodified = event.modifierFlags.intersection([.shift, .option, .control, .command]).isEmpty
        if unmodified, handleTableCellClick(at: point, clickCount: event.clickCount) { return }
        if activeTableCellField != nil {
            dismissTableCellEditor(commit: true)
            window?.makeFirstResponder(self)
        }
        let characterLocation = characterIndexForInsertion(at: point)

        if event.modifierFlags.contains(.command),
           markdownContainer?.openLink(at: characterLocation) == true {
            return
        }

        // Toggle a task checkbox only on a plain primary single click. With no
        // guard, a Shift-click (extend selection), an Option/Control-click, or
        // the second mouse-down of a double-click would flip the checkbox and
        // swallow the event instead of doing the modifier's normal job.
        let isPlainPrimaryClick = event.clickCount == 1 && unmodified
        if isPlainPrimaryClick,
           markdownContainer?.toggleTaskListCompletion(at: characterLocation) == true {
            return
        }

        // A click on a rendered `[toc]` row scrolls to that heading. Route
        // through the container's clamping navigation: the heading offset is
        // baked into the rendered glyph and can outlive an edit that shrank the
        // document (rendering is debounced), so an unclamped setSelectedRange
        // would throw NSRangeException.
        if isPlainPrimaryClick, let headingLocation = tableOfContentsHeadingLocation(forClickAt: point) {
            markdownContainer?.scrollToRange(NSRange(location: headingLocation, length: 0))
            return
        }

        if isPlainPrimaryClick, let target = generatedBlockCaretRedirect(at: characterLocation) {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: target, length: 0))
            return
        }

        // Double-clicking a rendered image opens it in a full-window lightbox.
        // A single click still falls through to place the caret for editing.
        if event.clickCount == 2, let preview = imagePreview(at: point) {
            MarkdownImageZoomOverlay.present(image: preview.image, altText: preview.altText, over: self)
            return
        }

        // Same plain-click rule as the checkbox toggle above: a modified click
        // keeps its normal meaning (extend selection, etc.) instead of opening
        // a cell editor or seeding a caret at a glyph carrier.
        if isPlainPrimaryClick,
           handleCodeLanguageLabelClick(at: point)
               || handleBlockImageGlyphClick(at: point) {
            return
        }

        if !event.modifierFlags.contains(.shift), let redirectedLocation = paragraphSeparatorCaretLocation(forCharacterIndex: characterLocation) {
            setSelectedRange(NSRange(location: redirectedLocation, length: 0))
            return
        }

        // A plain click on a code block's concealed ``` fence is steered onto the
        // editable code, not the fence (see `codeFenceContentRedirect`).
        if !event.modifierFlags.contains(.shift),
           let codeContent = codeFenceContentRedirect(forCharacterIndex: characterLocation) {
            setSelectedRange(NSRange(location: codeContent, length: 0))
            return
        }

        super.mouseDown(with: event)
    }
}
