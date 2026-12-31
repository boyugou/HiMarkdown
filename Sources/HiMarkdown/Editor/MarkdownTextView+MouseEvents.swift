import AppKit

extension MarkdownTextView {
    override func mouseDown(with event: NSEvent) {
        inlineEntry = nil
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
        if isPlainPrimaryClick, placeCaretBelowLastBlock(at: point, characterLocation: characterLocation) { return }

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
        if event.clickCount == 2, let preview = imagePreview(at: point), let image = preview.image {
            MarkdownImageZoomOverlay.present(image: image, altText: preview.altText, over: self)
            return
        }
        if isPlainPrimaryClick, handleMissingPictureClick(at: point) { return }

        // Same plain-click rule as the checkbox toggle above: a modified click
        // keeps its normal meaning (extend selection, etc.) instead of opening
        // a cell editor or seeding a caret at a glyph carrier.
        if isPlainPrimaryClick,
           handleCodeLanguageLabelClick(at: point)
           || handleBlockImageGlyphClick(at: point) {
            return
        }

        if let text = pointOnText(besideGapAt: point),
           let moved = event.moved(to: convert(text, to: nil)) {
            super.mouseDown(with: moved)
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

    /// TextKit maps the space after the last drawing back to its carrier
    /// (or to the closing fence). Use the drawing's lower edge to distinguish
    /// its padding from the empty writing line below.
    func placeCaretBelowLastBlock(at point: NSPoint, characterLocation: Int) -> Bool {
        guard let storage = textStorage, storage.length > 0, isEditable, !hasMarkedText(),
              markdownContainer?.sourceCodeMode == false else { return false }
        let end = storage.length
        let hit = min(characterLocation, end - 1)
        guard hit >= 0, characterLocation <= end,
              hasGeneratedBlockLine(at: hit) || codeFenceEdge(at: hit) == .closing else { return false }
        prepareForBlockNavigation()
        guard storage.length == end, hasBlockWritingEdge(at: end) else { return false }
        let last = NSRange(location: end - 1, length: 1)
        let bottom: CGFloat?
        if hasGeneratedBlockLine(at: last.location) {
            bottom = generatedBlockRect(at: last.location)?.maxY
        } else {
            bottom = pageDecorations?.codePanels(in: last).last?.rect.maxY
        }
        guard let bottom, point.y >= bottom else { return false }
        window?.makeFirstResponder(self)
        moveToEndOfDocument(nil)
        return true
    }

    /// The gap between two blocks has no caret of its own. A click in it means the nearer line, at
    /// the same distance from the margin. Nil if the point is not in a gap, or if a drawing or code
    /// is what it is nearest to.
    func pointOnText(besideGapAt point: NSPoint) -> NSPoint? {
        guard let gap = paragraphSeparatorRange(at: characterIndexForInsertion(at: point)),
              let textStorage, let rect = lineRect(at: gap.location),
              rect.minY...rect.maxY ~= point.y else { return nil }
        let isAbove = point.y < rect.midY && gap.location > 0
        let neighbor = isAbove ? gap.location - 1 : NSMaxRange(gap)
        guard neighbor < textStorage.length else { return nil }
        let start = (string as NSString).lineRange(for: NSRange(location: neighbor, length: 0)).location
        let drawn: [NSAttributedString.Key] = [
            .hiMarkdownBlockImageGlyph, .hiMarkdownGeneratedBlockLine, .hiMarkdownCodeBlock,
            .hiMarkdownParagraphSeparatorBlank, .hiMarkdownImagePreview
        ]
        let attributes = textStorage.attributes(at: start, effectiveRange: nil)
        guard drawn.allSatisfy({ attributes[$0] == nil }), frozenTableBlock(containing: start) == nil,
              let line = lineRect(at: neighbor) else { return nil }
        return NSPoint(x: point.x, y: isAbove ? line.maxY - 1 : line.minY + 1)
    }

    /// The room of the text in the line at `location`, without the space above and below it.
    private func lineRect(at location: Int) -> NSRect? {
        guard let layoutManager,
              let glyph = renderableGlyphRange(forCharacterRange: NSRange(location: location, length: 1))?.location
        else { return nil }
        return layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}

private extension NSEvent {
    func moved(to location: NSPoint) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: modifierFlags, timestamp: timestamp,
            windowNumber: windowNumber, context: nil, eventNumber: eventNumber, clickCount: clickCount,
            pressure: pressure
        )
    }
}
