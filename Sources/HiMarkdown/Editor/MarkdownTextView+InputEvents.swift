import AppKit

extension MarkdownTextView {
    /// Command + mouse-wheel scroll zooms the editor font size and preserves
    /// normal scrolling. Restricted to a physical scroll wheel (non-precise
    /// deltas): trackpads and the Magic Mouse send precise deltas and zoom via
    /// pinch (`magnify`) instead, so merely holding Command to begin a keyboard
    /// shortcut can't let an incidental two-finger movement resize the editor
    /// before the shortcut's key is pressed.
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command),
              !event.hasPreciseScrollingDeltas,
              EditorPreferences.gestureZoom() else {
            markdownContainer?.writingViewportAnchor = nil
            super.scrollWheel(with: event)
            return
        }
        let key = EditorPreferences.fontSizeKey
        let defaults = UserDefaults.standard
        let current = defaults.object(forKey: key) as? Double ?? EditorPreferences.defaultFontSize
        let magnification = MarkdownFontZoom.scrollMagnification(deltaY: Double(event.scrollingDeltaY))
        let proposed = MarkdownFontZoom.zoomed(current, magnification: magnification)
        if abs(proposed - current) >= 0.25 {
            defaults.set(proposed, forKey: key)
        }
    }

    override func keyDown(with event: NSEvent) {
        if deliverToPendingTableCell({ $0.keyDown(with: event) }) { return }
        guard markdownContainer?.resolveWorkspaceRevealBeforeInput() != false else { return }
        markdownContainer?.writingViewportAnchor = nil
        // AppKit can map Shift-Return to insertNewline: when the menu
        // equivalent does not claim it. Handle the modifier before that
        // mapping so this path and the Writing menu perform the same edit.
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if modifiers == .shift, event.charactersIgnoringModifiers == "\r",
           markdownContainer?.applyHardLineBreakEdit() == true {
            return
        }
        super.keyDown(with: event)
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if replacementRange.location == NSNotFound,
           deliverToPendingTableCell({ $0.insertText(insertString, replacementRange: replacementRange) }) { return }
        if replacementRange.location == NSNotFound, !hasMarkedText(),
           markdownContainer?.resolveWorkspaceRevealBeforeInput() == false { return }
        // A name in Chinese arrives as one piece from the input method.
        defer { wikilinkNames.update(isWriting: true) }
        if let candidate = insertString as? String ?? (insertString as? NSAttributedString)?.string,
           commitFormattedComposition(with: candidate, replacing: replacementRange) {
            return
        }
        if replacementRange.location == NSNotFound, !isPerformingPaste {
            markdownContainer?.indentListItemCode(forTyping: insertString)
        }
        // While an input method is composing (marked text present), the system
        // can route a commit through insertText before the marked text is
        // cleared. Paired-delimiter and smart-punctuation auto-edits apply a
        // structured edit that bypasses the normal commit/unmark, which would
        // corrupt the composition (a hazard for CJK and dead-key input), so they
        // are suppressed until composition finishes — super handles the commit.
        if !hasMarkedText(), markdownContainer?.pendingInlineFormat == nil {
            if let typed = insertString as? String, !isPerformingPaste,
               MarkdownPairedDelimiterTyping.handles(typed) || typed == "-",
               markdownContainer?.startParagraphWithPunctuation(
                   typed, at: replacementRange.location == NSNotFound ? selectedRange() : replacementRange
               ) == true { return }
            if let typed = insertString as? String, typed == "`" || typed == "~", !isPerformingPaste,
               markdownContainer?.applyCodeFenceCloser(typed, replacing: replacementRange) == true {
                return
            }
            if handleLiteralBacktick(insertString, replacing: replacementRange) { return }

            if let typed = insertString as? String,
               MarkdownPairedDelimiterTyping.handles(typed) || typed == " " || typed == "\t" || typed == "$",
               markdownContainer?.replaceFormattedSelection(
                   in: replacementRange.location == NSNotFound ? selectedRange() : replacementRange, with: typed
               ) == true {
                return
            }
            if insertString as? String == "$", !isPerformingPaste,
               markdownContainer?.applyClosingDisplayMathDollar(replacing: replacementRange) == true {
                return
            }

            if markdownContainer?.isApplyingStructuredEdit != true,
               let delimiter = insertString as? String,
               markdownContainer?.applyPairedDelimiterTypingEdit(
                   delimiter: delimiter,
                   replacementRange: replacementRange
               ) == true {
                return
            }

            if markdownContainer?.isApplyingStructuredEdit != true,
               let typed = insertString as? String, typed == " " || typed == "\t",
               markdownContainer?.applyEmphasisPairWhitespaceEdit(
                   typed,
                   replacementRange: replacementRange
               ) == true {
                return
            }

            if markdownContainer?.isApplyingStructuredEdit != true,
               let typed = insertString as? String,
               markdownContainer?.applySmartPunctuationEdit(
                   typed: typed,
                   replacementRange: replacementRange.location == NSNotFound ? selectedRange() : replacementRange
               ) == true {
                return
            }
        }

        preservingTerminalContentsViewport(for: insertString, replacing: replacementRange) {
            prepareForNativeTyping(replacing: replacementRange)
            // A storage edit alone (for example a programmatic replacement)
            // shouldn't reveal a table the writer never started typing.
            let container = markdownContainer
            let wasTyping = container?.tableSourceInput.isTyping ?? false
            container?.tableSourceInput.isTyping = true
            defer { container?.tableSourceInput.isTyping = wasTyping }
            super.insertText(insertString, replacementRange: replacementRange)
        }
        // Only auto-show completion on single-character typing — not on a
        // multi-character paste/replacement — so the list never pops while
        // dropping a block of text in.
        if (insertString as? String)?.count == 1 {
            autoCompleteMarkupTokenIfNeeded()
        }
    }

    override func insertNewline(_ sender: Any?) {
        if markdownContainer?.handleDirectReturnCommand(selectedRange: selectedRange()) == true {
            return
        }

        super.insertNewline(sender)
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
        if markdownContainer?.handleDirectCommandReturnCommand(selectedRange: selectedRange()) == true {
            return
        }

        super.insertNewlineIgnoringFieldEditor(sender)
    }

    override func deleteBackward(_ sender: Any?) {
        if !hasMarkedText(), markdownContainer?.applyPendingEmphasisBackspace() == true {
            return
        }
        super.deleteBackward(sender)
    }

    /// Tab block-indents the selected lines when several are selected inside a
    /// code block; a single caret keeps the default tab insertion.
    override func insertTab(_ sender: Any?) {
        if markdownContainer?
            .handleDirectTabCommand(selectionSpansMultipleLines: selectionSpansMultipleLines()) == true {
            return
        }
        super.insertTab(sender)
    }

    /// Shift+Tab outdents: markdown-aware first (lists / blockquotes), then
    /// code-block lines. Falls through to the default when neither applies.
    override func insertBacktab(_ sender: Any?) {
        if markdownContainer?.handleDirectBacktabCommand() == true {
            return
        }
        super.insertBacktab(sender)
    }

    private func selectionSpansMultipleLines() -> Bool {
        let range = selectedRange()
        guard range.length > 0 else { return false }
        let source = string as NSString
        let start = source.lineRange(for: NSRange(location: range.location, length: 0))
        return NSMaxRange(range) > NSMaxRange(start)
    }
}
