import AppKit

extension MarkdownTextViewContainer {
    @objc func selectCurrentLine() {
        guard isActiveEditor,
              let range = singleSelectedRange() else { return }
        let lineRange = MarkdownSelectionHelpers.lineRangeExcludingNewline(
            in: textView.string,
            at: range.location
        )
        textView.setSelectedRange(lineRange)
    }

    @objc func selectCurrentWord() {
        guard isActiveEditor,
              let range = singleSelectedRange() else { return }
        let proposed = NSRange(location: range.location, length: 0)
        let wordRange = textView.selectionRange(forProposedRange: proposed, granularity: .selectByWord)
        textView.setSelectedRange(wordRange)
    }

    @objc func selectCurrentParagraph() {
        guard isActiveEditor,
              let range = singleSelectedRange() else { return }
        let paragraphRange = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(
            in: textView.string,
            at: range.location
        )
        textView.setSelectedRange(paragraphRange)
    }

    @objc func duplicateCurrentLine() {
        guard isActiveEditor,
              let range = singleSelectedRange(),
              let edit = MarkdownLineDuplicationEdit.edit(text: textView.string, selectedRange: range) else {
            return
        }

        applyRenumberedEdit(edit, actionName: "Duplicate Line", renumbersInSourceMode: false)
    }

    @objc func deleteCurrentLine() {
        guard isActiveEditor,
              let range = singleSelectedRange() else { return }
        let preservesItemOffset = range.length == 0 && !sourceCodeMode && !caretIsInLiteralTypingContext(range.location)
        guard let edit = MarkdownLineDeletionEdit.edit(
            text: textView.string,
            selectedRange: range,
            preservesOrderedItemOffset: preservesItemOffset
        ) else {
            return
        }

        applyRenumberedEdit(edit, actionName: "Delete Line", renumbersInSourceMode: false)
    }

    @objc func moveCurrentLineUp() {
        applyLineMove(.up)
    }

    @objc func moveCurrentLineDown() {
        applyLineMove(.down)
    }

    @objc func jumpToPreviousHeading() {
        guard isActiveEditor else { return }
        let items = currentOutlineItemsForNavigation()
        let cursor = textView.selectedRange().location
        guard let target = MarkdownOutline.adjacentHeading(in: items, anchorLocation: cursor, forward: false) else { return }
        scrollToRange(target.sourceRange)
    }

    @objc func jumpToNextHeading() {
        guard isActiveEditor else { return }
        let items = currentOutlineItemsForNavigation()
        let cursor = textView.selectedRange().location
        guard let target = MarkdownOutline.adjacentHeading(in: items, anchorLocation: cursor, forward: true) else { return }
        scrollToRange(target.sourceRange)
    }

    /// Outline items for navigation (keyboard jump-to-heading commands, the
    /// VoiceOver heading rotor). Internal, not private, so
    /// `MarkdownTextView+AccessibilityRotor.swift` can share it.
    func currentOutlineItemsForNavigation() -> [MarkdownOutlineItem] {
        if let items = cachedOutlineItems, cachedOutlineTextVersion == textVersion {
            return items
        }
        let items = MarkdownOutline.items(for: textView.string)
        cachedOutlineItems = items
        cachedOutlineTextVersion = textVersion
        return items
    }

    @objc func sortSelectedLinesAscending() {
        applyLineSort(ascending: true)
    }

    @objc func sortSelectedLinesDescending() {
        applyLineSort(ascending: false)
    }

    private func applyLineSort(ascending: Bool) {
        guard isActiveEditor,
              let range = singleSelectedRange(),
              let edit = MarkdownLineSortEdit.edit(
                text: textView.string,
                selectedRange: range,
                ascending: ascending
              ) else {
            return
        }

        applyRenumberedEdit(edit, actionName: ascending ? "Sort Ascending" : "Sort Descending", renumbersInSourceMode: false)
    }

    private func applyLineMove(_ direction: MarkdownLineMoveDirection) {
        guard isActiveEditor,
              let range = singleSelectedRange(),
              let edit = MarkdownLineMoveEdit.edit(
                text: textView.string,
                selectedRange: range,
                direction: direction
              ) else {
            return
        }

        applyRenumberedEdit(edit, actionName: direction == .up ? "Move Line Up" : "Move Line Down", renumbersInSourceMode: false)
    }

    @objc func handleMoveSectionUp(_ notification: Notification) {
        guard isCommandTargetWindow,
              let location = sectionLocation(from: notification) else { return }
        applyOutlineSectionMove(headingLocation: location, move: .up)
    }

    @objc func handleMoveSectionDown(_ notification: Notification) {
        guard isCommandTargetWindow,
              let location = sectionLocation(from: notification) else { return }
        applyOutlineSectionMove(headingLocation: location, move: .down)
    }

    /// Moves the outline section whose heading begins at `headingLocation` up or
    /// down among its siblings, carrying its whole subtree. Returns `true` when
    /// an edit was applied. The caret lands on the moved heading.
    @discardableResult
    func applyOutlineSectionMove(headingLocation: Int, move: MarkdownSectionMove) -> Bool {
        guard let edit = MarkdownOutlineReorder.edit(
            in: textView.string,
            headingAt: headingLocation,
            move: move
        ) else {
            return false
        }

        apply(
            replacementString: edit.replacement,
            replacementRange: edit.range,
            selectedRangeAfterEdit: NSRange(location: edit.movedHeadingLocation, length: 0),
            actionName: move == .up ? "Move Section Up" : "Move Section Down"
        )
        return true
    }

    private func sectionLocation(from notification: Notification) -> Int? {
        (notification.object as? NSNumber)?.intValue
    }

    func scrollToRange(_ range: NSRange, placeCaretPastRange: Bool = false, anchorNearTop: Bool = false, selectsRange: Bool = false) {
        let length = (textView.string as NSString).length
        let clampedLocation = max(0, min(range.location, length))
        let clampedLength = max(0, min(range.length, length - clampedLocation))
        let clamped = NSRange(location: clampedLocation, length: clampedLength)
        // A content-search hit (Find in Folder) selects and flashes the matched
        // text so the user lands on it, rather than collapsing to an empty caret
        // at its start the way heading/outline navigation does.
        if selectsRange, clamped.length > 0 {
            textView.setSelectedRange(clamped)
            if anchorNearTop, scrollRangeToTopOfViewport(clamped) {} else {
                textView.scrollRangeToVisible(clamped)
            }
            textView.showFindIndicator(for: clamped)
            textView.window?.makeFirstResponder(textView)
            return
        }
        // When `placeCaretPastRange` is set (outline click), drop the caret
        // JUST PAST the target range rather than at its start. The outline
        // passes the heading's full source range, and a caret at the start
        // triggers the markup-reveal visibility policy — the `###` would
        // suddenly appear, looking like the user accidentally "entered" the
        // heading to edit it. Past the upper bound the heading stays in its
        // rendered, concealed-markup form while still being visible, and the
        // caret sits at a reasonable spot for typing follow-on content.
        // The default (false) preserves the heading-jump / goToLine
        // semantics where the caret SHOULD land at the start of the target.
        let caret = placeCaretPastRange ? clamped.location + clamped.length : clamped.location
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        if anchorNearTop, scrollRangeToTopOfViewport(clamped) {
            // positioned explicitly
        } else {
            textView.scrollRangeToVisible(clamped)
        }
        textView.window?.makeFirstResponder(textView)
    }

    /// Scrolls so `range` sits a small margin below the top of the viewport,
    /// rather than doing the minimum scroll that merely makes it visible.
    /// Outline navigation uses this so jumping to a section brings the heading
    /// to the top with its content below — a heading already partly visible at
    /// the bottom edge (or near the document end) still moves to a comfortable
    /// reading position. Clamped to the valid scroll range so the last section
    /// settles at the document's natural bottom instead of over-scrolling.
    /// Returns false when layout geometry is unavailable so the caller can fall
    /// back to `scrollRangeToVisible`.
    private func scrollRangeToTopOfViewport(_ range: NSRange) -> Bool {
        guard let layoutManager = textView.layoutManager, let textContainer = textView.textContainer else {
            return false
        }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        guard glyphRange.location != NSNotFound else { return false }
        // Force layout up to the target so its rect — and the document height
        // used to clamp — reflect real geometry.
        layoutManager.ensureLayout(forCharacterRange: range)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.y += textView.textContainerOrigin.y

        let topMargin: CGFloat = 24
        let viewportHeight = scrollView.contentView.bounds.height
        let maxOriginY = max(0, textView.bounds.height - viewportHeight)
        let targetOriginY = min(max(0, rect.minY - topMargin), maxOriginY)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetOriginY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        return true
    }

    /// Scrolls to a reveal range queued in `WorkspaceRevealStore` for this
    /// container's document, if any. Posted after opening a Find in Folder
    /// match so the already-active document — which is not rebuilt, so the
    /// editor's `make/updateNSView` setup path would not consume the store —
    /// still scrolls to the hit. One-shot via the store's consume.
    @objc func handleConsumePendingReveal() {
        guard textView.window != nil,
              let range = WorkspaceRevealStore.shared.consume(for: documentURL) else {
            return
        }
        // Select and flash the match, matching the newly-opened-document reveal
        // path, so the hit is visibly highlighted in an already-active document too.
        scrollToRange(range, selectsRange: true)
    }

    @objc func handleScrollToRange(_ notification: Notification) {
        guard isCommandTargetWindow,
              let value = notification.object as? NSValue else {
            return
        }

        // The outline sidebar is the source of these notifications; drop the
        // caret past the target heading so the heading's markup stays
        // concealed (navigate, don't enter-edit).
        scrollToRange(value.rangeValue, placeCaretPastRange: true)
    }

    @objc func handleGoToLine(_ notification: Notification) {
        // Command-target window only: otherwise every open window's container
        // would stack its own "Go to Line" modal in response to one command.
        guard isCommandTargetWindow else {
            return
        }

        let selectionLocation = MarkdownSelectedRangeResolver.notificationLocation(
            from: textView.selectedRanges.map(\.rangeValue),
            sourceLength: (textView.string as NSString).length
        )
        let currentLine = MarkdownLineNavigator.oneBasedLineNumber(containing: selectionLocation, in: textView.string)
        let requestedLine = lineNumber(from: notification) ?? requestLineNumber(textView.window, currentLine)
        guard let requestedLine,
              let range = MarkdownLineNavigator.range(forOneBasedLine: requestedLine, in: textView.string) else {
            return
        }

        scrollToRange(range)
    }

    @MainActor
    static func requestLineNumberFromPanel(window: NSWindow?, currentLine: Int) -> Int? {
        let alert = NSAlert()
        alert.messageText = L("Go to Line")
        alert.informativeText = String(format: L("Enter a line number. Current line: %d."), currentLine)
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("Go"))
        alert.addButton(withTitle: L("Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = L("Line number")
        field.stringValue = "\(currentLine)"
        field.selectText(nil)
        alert.accessoryView = field

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            return nil
        }

        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value > 0 else {
            return nil
        }

        return value
    }

    private func lineNumber(from notification: Notification) -> Int? {
        if let value = notification.object as? Int {
            return value
        }

        if let value = notification.object as? NSNumber {
            return value.intValue
        }

        if let value = notification.object as? String {
            return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return nil
    }
}
