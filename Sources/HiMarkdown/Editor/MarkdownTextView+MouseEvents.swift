import AppKit

extension MarkdownTextView {
    override func mouseDown(with event: NSEvent) {
        markdownContainer?.writingViewportAnchor = nil
        cancelPendingTableCellOpen()
        // Most branches below handle the click themselves and never reach `super`,
        // which is where AppKit lets the input method commit its composition.
        commitInputMethodComposition()

        let point = convert(event.locationInWindow, from: nil)
        let unmodified = event.modifierFlags.isDisjoint(with: [.shift, .option, .control, .command])
        if unmodified, handleTableCellClick(at: point, clickCount: event.clickCount) { return }
        if activeTableCellField != nil {
            dismissTableCellEditor(commit: true)
            window?.makeFirstResponder(self)
        }
        let isPlainPrimaryClick = event.clickCount == 1 && unmodified
        if !event.modifierFlags.contains(.shift),
           handleTableOfContentsClick(at: point, followsLinks: isPlainPrimaryClick) {
            return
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
        if isPlainPrimaryClick, handleTaskCheckboxClick(at: point) { return }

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

        if !event.modifierFlags.contains(.shift),
           let redirectedLocation = paragraphSeparatorCaretLocation(forCharacterIndex: characterLocation) {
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

        let textVersion = markdownContainer?.textVersion
        var marginCarrier: Int?
        withRenderedBlockSelection(.pointer) {
            // This gesture has already refreshed pending character renders.
            if unmodified { marginCarrier = renderedTableCarrierBeside(point) }
            super.mouseDown(with: event)
        }
        if let marginCarrier, markdownContainer?.textVersion == textVersion {
            finishTableMarginClick(at: point, carrierLocation: marginCarrier, clickCount: event.clickCount)
        }
    }
}
