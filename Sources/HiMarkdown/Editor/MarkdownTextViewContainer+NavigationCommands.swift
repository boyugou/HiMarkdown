import AppKit

extension MarkdownTextViewContainer {
    /// An empty writing position outside a rendered block has no source
    /// line. Its offset belongs to a hidden fence, table row or directive.
    private func lineCommandSelection() -> NSRange? {
        guard let range = singleSelectedRange(), writingParagraph(in: range) == nil else { return nil }
        return range
    }

    @objc func selectCurrentLine() {
        guard isActiveEditor,
              let range = lineCommandSelection() else { return }
        let lineRange = MarkdownSelectionHelpers.lineRangeExcludingNewline(
            in: textView.string,
            at: range.location
        )
        textView.setSelectedRange(lineRange)
    }

    @objc func selectCurrentWord() {
        guard isActiveEditor,
              let range = lineCommandSelection() else { return }
        let proposed = NSRange(location: range.location, length: 0)
        let wordRange = textView.selectionRange(forProposedRange: proposed, granularity: .selectByWord)
        textView.setSelectedRange(wordRange)
    }

    @objc func selectCurrentParagraph() {
        guard isActiveEditor,
              let range = lineCommandSelection() else { return }
        let paragraphRange = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(
            in: textView.string,
            at: range.location
        )
        textView.setSelectedRange(paragraphRange)
    }

    @objc func duplicateCurrentLine() {
        guard isActiveEditor,
              let range = lineCommandSelection(),
              let edit = MarkdownLineDuplicationEdit.edit(text: textView.string, selectedRange: range) else {
            return
        }

        applyRenumberedEdit(edit, actionName: "Duplicate Line", renumbersInSourceMode: false)
    }

    @objc func deleteCurrentLine() {
        guard isActiveEditor,
              let range = lineCommandSelection() else { return }
        let preservesItemOffset = range.length == 0 && !sourceCodeMode && !caretIsInLiteralTypingContext(range.location)
        guard let edit = MarkdownLineDeletionEdit.edit(
            text: textView.string,
            selectedRange: range,
            preservesOrderedItemOffset: preservesItemOffset
        ) else {
            return
        }

        applyLineDeletion(edit, actionName: "Delete Line")
    }

    func applyLineDeletion(_ edit: MarkdownBlockEdit, actionName: String) {
        if edit.replacementString.isEmpty, removeBreakBesideBlock(in: edit.replacementRange) { return }
        applyRenumberedEdit(edit, actionName: actionName, renumbersInSourceMode: false)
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
        guard let target = MarkdownOutline.adjacentHeading(in: items, anchorLocation: cursor, forward: false)
        else { return }
        navigateToHeading(target.sourceRange)
    }

    @objc func jumpToNextHeading() {
        guard isActiveEditor else { return }
        let items = currentOutlineItemsForNavigation()
        let cursor = textView.selectedRange().location
        guard let target = MarkdownOutline.adjacentHeading(in: items, anchorLocation: cursor, forward: true)
        else { return }
        navigateToHeading(target.sourceRange)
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
              let range = lineCommandSelection(),
              let edit = MarkdownLineSortEdit.edit(
                  text: textView.string,
                  selectedRange: range,
                  ascending: ascending
              ) else {
            return
        }

        applyRenumberedEdit(
            edit,
            actionName: ascending ? "Sort Ascending" : "Sort Descending",
            renumbersInSourceMode: false
        )
    }

    private func applyLineMove(_ direction: MarkdownLineMoveDirection) {
        guard isActiveEditor else { return }
        textView.prepareForBlockNavigation()
        guard let range = lineCommandSelection(),
              let edit = MarkdownLineMoveEdit.edit(
                  text: textView.string,
                  selectedRange: range,
                  direction: direction, renderedBlock: renderedNeighbor(of:)
              ) else {
            return
        }

        applyRenumberedEdit(
            edit,
            actionName: direction == .up ? "Move Line Up" : "Move Line Down",
            renumbersInSourceMode: false
        )
    }

    /// A visible grid or fenced panel is one neighbor. A physical row by
    /// itself would detach the last table entry or move a closing fence.
    private func renderedNeighbor(of line: NSRange) -> NSRange? {
        guard !sourceCodeMode, line.length > 0 else { return nil }
        let source = sourceTextStorage.string as NSString
        if let table = textView.frozenTableBlock(containing: line.location),
           NSIntersectionRange(table, line).length > 0 {
            return source.lineRange(for: table)
        }
        guard let marker = MarkdownFencedBlockDeletion.openingMarker(in: line, source: source),
              let block = currentFencedBlock(at: marker, source: source) else { return nil }
        let whole = source.lineRange(for: block)
        guard line.location == whole.location || line.upperBound == whole.upperBound else { return nil }
        return whole
    }

    @objc func handleMoveSectionUp(_ notification: Notification) {
        handleOutlineMove(notification, move: .up)
    }

    @objc func handleMoveSectionDown(_ notification: Notification) {
        handleOutlineMove(notification, move: .down)
    }

    private func handleOutlineMove(_ notification: Notification, move: MarkdownSectionMove) {
        guard let window = notification.object as? NSWindow, textView.window === window,
              let heading = notification.userInfo?[OutlineMoveNotificationKey.heading] as? MarkdownOutlineItem
        else { return }
        applyOutlineSectionMove(headingLocation: heading.sourceRange.location, move: move, expectedHeading: heading)
    }

    /// Moves a whole outline section and lets the editing selection follow the
    /// same source text through the swap.
    @discardableResult
    func applyOutlineSectionMove(
        headingLocation: Int, move: MarkdownSectionMove, expectedHeading: MarkdownOutlineItem? = nil
    ) -> Bool {
        let originalLength = sourceTextStorage.length
        let session = installedDocumentSessionID
        let pendingCell = textView.activeTableCellField?.editContext
        let pendingEditPrecedesHeading = (pendingCell?.carrierLocation ?? NSNotFound) < headingLocation
            || textView.markedRange().location < headingLocation
        textView.commitInputMethodComposition()
        textView.dismissTableCellEditor(commit: true)
        guard installedDocumentSessionID == session else { return false }

        // Finishing a live cell can change the number of characters before the
        // heading. Validate the originating Outline row against the new source.
        let delta = pendingEditPrecedesHeading ? sourceTextStorage.length - originalLength : 0
        let expected = expectedHeading.map { heading in
            MarkdownOutlineItem(
                level: heading.level,
                title: heading.title,
                sourceRange: NSRange(
                    location: heading.sourceRange.location + delta,
                    length: heading.sourceRange.length
                )
            )
        }
        let originalSelection = singleSelectedRange()
        let markerLength: Int
        if !sourceCodeMode, lastRenderedTextVersion == textVersion,
           let originalSelection, originalSelection.location < sourceTextStorage.length,
           let contentStart = textView.frozenBlockMarkupCaretRedirect(forCharacterIndex: originalSelection.location) {
            markerLength = contentStart - originalSelection.location
        } else {
            markerLength = 0
        }
        let selection = originalSelection.map { range in
            range.length == 0 ? NSRange(location: range.location + markerLength, length: 0) : range
        }
        guard let edit = MarkdownOutlineReorder.edit(
            in: textView.string, headingAt: headingLocation + delta, move: move,
            selection: selection, expectedHeading: expected
        ) else { return false }

        let destination: NSRange
        if let mapped = edit.selectedRangeAfterEdit {
            // A formerly nonempty selection can collapse at the start of a
            // concealed heading. Keep that new caret inside the editable text.
            let offset = mapped.length == 0 && (originalSelection?.length ?? 0) > 0 ? markerLength : 0
            destination = NSRange(location: mapped.location + offset, length: mapped.length)
        } else {
            let titleEnd = endOfHeadingTitle(in: edit.originalHeadingRange)
            let offsetInHeading = titleEnd - edit.originalHeadingRange.location
            destination = NSRange(location: edit.movedHeadingLocation + offsetInHeading, length: 0)
        }
        textView.window?.makeFirstResponder(textView)
        textView.breakUndoCoalescing()
        applyStructuredReplacements(
            [(range: edit.range, replacement: edit.replacement)],
            selectedRangeAfterEdit: destination,
            actionName: move == .up ? "Move Section Up" : "Move Section Down",
            revealsSelectionAfterEdit: true
        )
        return true
    }

    func scrollToRange(_ range: NSRange, selectsRange: Bool = false) {
        pendingDocumentViewport = nil
        cancelLinkedHeading()
        let length = (textView.string as NSString).length
        let clampedLocation = max(0, min(range.location, length))
        let clampedLength = max(0, min(range.length, length - clampedLocation))
        let clamped = NSRange(location: clampedLocation, length: clampedLength)
        // A content-search hit (Find in Folder) selects and flashes the matched
        // text so the user lands on it, rather than collapsing to an empty caret
        // at its start the way heading/outline navigation does.
        if selectsRange, clamped.length > 0 {
            textView.setSelectedRange(clamped)
            textView.scrollRangeToVisible(clamped)
            textView.showFindIndicator(for: clamped)
        } else {
            textView.setSelectedRange(NSRange(location: clamped.location, length: 0))
            textView.scrollRangeToVisible(clamped)
        }
        textView.window?.makeFirstResponder(textView)
    }

    /// Heading navigation brings the first visual line into a reading position.
    /// The outline places its caret at the end of the title. Other entry points
    /// put the insertion position at the start of the heading.
    func navigateToHeading(_ range: NSRange, caretAtEnd: Bool = false) {
        let originalLength = sourceTextStorage.length
        guard MarkdownSelectionRangeValidator.isValid(range, sourceLength: originalLength) else { return }
        let session = installedDocumentSessionID
        pendingDocumentViewport = nil
        cancelLinkedHeading()
        writingViewportAnchor = nil
        let preferredX = scrollView.contentView.bounds.minX
        let table = textView.activeTableCellField?.editContext
        let tableBeforeHeading = table.map { $0.carrierLocation < range.location } == true
        textView.commitInputMethodComposition()
        textView.dismissTableCellEditor(commit: true)
        guard installedDocumentSessionID == session else { return }
        let delta = tableBeforeHeading ? sourceTextStorage.length - originalLength : 0
        let heading = NSRange(location: range.location + delta, length: range.length)
        guard MarkdownSelectionRangeValidator.isValid(heading, sourceLength: sourceTextStorage.length) else { return }

        textView.window?.makeFirstResponder(textView)
        let caret = caretAtEnd ? endOfHeadingTitle(in: heading) : heading.location
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        // A heading jump is a reading gesture, including in Typewriter Mode.
        // Subsequent typing schedules its own normal recenter.
        cancelTypewriterRecenter()
        preservesTypewriterReadingPosition = typewriterMode
        if isDeferringWidthTracking {
            finalizeDeferredWidthTracking()
        } else if !sourceCodeMode || lastRenderedTextVersion != textVersion {
            applyMarkdownRendering(preservingSelection: true)
        }
        guard let layoutManager = textView.layoutManager,
              let glyph = textView.renderableGlyphRange(forCharacterRange: NSRange(
                  location: heading.location,
                  length: 1
              )) else {
            textView.scrollRangeToVisible(heading)
            return
        }
        let visible = scrollView.contentView.bounds
        let text = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph.location, effectiveRange: nil)
            .offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
        // Preserve a useful zoom pan. If it misses the heading entirely, bring
        // the start of the text back within the viewport.
        let x = text.maxX > preferredX && text.minX < preferredX + visible.width ? preferredX : text.minX - 16
        let starts = sourceTextStorage.sourceLineStarts
        let line = MarkdownTextStorage.sourceLineIndex(at: heading.location, in: starts)
        let anchor = ModeViewportAnchor(
            sourceLine: line,
            offsetInLine: heading.location - starts[line],
            affinity: .downstream,
            yInViewport: 4,
            horizontalOrigin: x
        )
        writingViewportAnchor = (textVersion, textView.selectedRange(), anchor)
        restoreModeViewportAnchor(anchor)
    }

    private func endOfHeadingTitle(in range: NSRange) -> Int {
        guard !sourceCodeMode else { return NSMaxRange(range) }
        let markup = (sourceTextStorage.string as NSString).substring(with: range)
        for block in renderer.parse(markup).blocks {
            if case .heading = block.kind {
                return range.location + NSMaxRange(block.contentRange)
            }
        }
        return NSMaxRange(range)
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

        // Keep the caret away from the heading's concealed Markdown delimiters.
        navigateToHeading(value.rangeValue, caretAtEnd: true)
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
