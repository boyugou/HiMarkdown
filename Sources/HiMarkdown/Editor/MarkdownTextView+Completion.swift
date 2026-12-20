import AppKit

extension MarkdownTextView {
    /// The active markup-aware completion at the caret: a code-fence language
    /// info-string, or an in-progress `:emoji` shortcode. `nil` when neither
    /// applies, so AppKit's default (spelling) completion takes over.
    private func activeMarkupCompletion() -> (range: NSRange, matches: [String])? {
        let caret = selectedRange().location
        if let fence = fenceLanguageCompletion(at: caret) {
            let prefixRange = NSRange(location: fence.range.location, length: caret - fence.range.location)
            return (prefixRange, CodeFenceLanguageCompletion.matches(forPrefix: fence.prefix))
        }
        // `:shortcode:` stays literal inside code or math (it never renders as an
        // emoji there), so offering an emoji completion in those regions would
        // suggest an expansion that won't happen — suppress it.
        if EditorPreferences.emojiAutocomplete(),
           !caretIsInLiteralContext(at: caret),
           let emoji = EmojiShortcodeCompletion.context(in: string, caretLocation: caret) {
            return (emoji.range, EmojiShortcodeCompletion.matches(forPrefix: emoji.prefix))
        }
        return nil
    }

    private func fenceLanguageCompletion(at caret: Int) -> (range: NSRange, prefix: String)? {
        guard let context = CodeFenceLanguageCompletion.infoStringContext(in: string, caretLocation: caret),
              let container = markdownContainer else { return nil }
        let line = (string as NSString).lineRange(for: NSRange(location: caret, length: 0))
        let origin = renderedFenceOrigin(at: line.location)
        if let origin, origin != line.location { return nil }
        if origin == nil, container.lastRenderedTextVersion == container.textVersion, !container.sourceCodeMode {
            return nil
        }
        return context
    }

    private func renderedFenceOrigin(at location: Int) -> Int? {
        guard let container = markdownContainer,
              container.lastRenderedTextVersion == container.textVersion
              || container.reparseTracker.firstUnparsedEditLocation.map({ $0 >= location }) == true else { return nil }
        if container.sourceCodeMode {
            guard let textStorage, location < textStorage.length else { return nil }
            return textStorage.attribute(.hiMarkdownSourceFenceOrigin, at: location, effectiveRange: nil) as? Int
        }
        guard let blocks = container.lastRenderedReparseBlocks,
              let index = container.lastRenderedBlockIndex else { return nil }
        let point = NSRange(location: location, length: 0)
        for candidate in index.candidateIndices(touching: point) {
            let block = blocks[candidate]
            if case .fencedCodeBlock = block.kind, NSLocationInRange(location, block.sourceRange) {
                return block.markupRange?.location
            }
        }
        return nil
    }

    private func isFenceOpening(_ block: MarkdownBlock, at location: Int) -> Bool {
        guard case .fencedCodeBlock = block.kind else { return false }
        return block.markupRange?.location == location
    }

    /// Whether the caret sits in a code or math region — places where a
    /// `:shortcode:` is literal. Code is read from the rendered attributes (the
    /// same way the smart-punctuation gate does); math from the last rendered
    /// parse (mirroring `MarkdownTextViewContainer`'s math gate).
    private func caretIsInLiteralContext(at caret: Int) -> Bool {
        if let textStorage, textStorage.length > 0 {
            let probe = min(max(0, caret - 1), textStorage.length - 1)
            if textStorage.attribute(.hiMarkdownCodeBlock, at: probe, effectiveRange: nil) != nil
                || textStorage.attribute(.hiMarkdownInlineCode, at: probe, effectiveRange: nil) != nil {
                return true
            }
        }
        return markdownContainer?.locationIsInMath(caret) ?? false
    }

    /// Restricts the completion partial-word range to the fence info-string or
    /// `:emoji` token when one is active, so the standard completion UI
    /// completes those rather than a prose word.
    override var rangeForUserCompletion: NSRange {
        activeMarkupCompletion()?.range ?? super.rangeForUserCompletion
    }

    /// Offers code-fence languages or emoji shortcodes (filtered by the typed
    /// prefix) when one is active; otherwise defers to AppKit's default
    /// (spelling-based) completions.
    override func completions(
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>
    ) -> [String]? {
        if let active = activeMarkupCompletion() {
            index.pointee = active.matches.isEmpty ? -1 : 0
            return active.matches
        }
        return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
    }

    /// Accepting a code-fence language completion with Return means "the
    /// language is set, now let me type code": the auto-shown completion panel
    /// otherwise swallows that Return (the standard panel consumes it to accept
    /// the suggestion), leaving the caret stranded on the fence line so the next
    /// keystrokes append to the info string. After inserting the language, move
    /// into the code body. Emoji completions keep the plain accept-only Return.
    override func insertCompletion(
        _ word: String,
        forPartialWordRange charRange: NSRange,
        movement: Int,
        isFinal: Bool
    ) {
        let acceptsCompletion = isFinal && movement != NSTextMovement.cancel.rawValue
        let fence = acceptsCompletion ? fenceBeingCompleted(in: charRange) : nil
        let selectionBefore = selectedRanges
        let textVersionBefore = markdownContainer?.textVersion
        let undo = fence == nil ? nil : undoManager
        if let undo {
            breakUndoCoalescing()
            undo.beginUndoGrouping()
        }
        defer {
            if let undo {
                if markdownContainer?.textVersion != textVersionBefore {
                    markdownContainer?.registerStructuredSelectionUndo(from: selectionBefore, to: selectedRanges)
                }
                undo.endUndoGrouping()
            }
        }
        if let fence, NSMaxRange(fence.token) > NSMaxRange(selectedRange()) {
            // AppKit replaces from the partial range's start through the
            // current insertion point. Include any untouched token suffix.
            setSelectedRange(NSRange(location: NSMaxRange(fence.token), length: 0))
        }
        super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: isFinal)
        guard let fence, movement == NSTextMovement.return.rawValue else { return }
        let updated = string as NSString
        var end = 0
        var contentEnd = 0
        updated.getLineStart(
            nil,
            end: &end,
            contentsEnd: &contentEnd,
            for: NSRange(location: fence.lineStart, length: 0)
        )
        if end == contentEnd {
            setSelectedRange(NSRange(location: contentEnd, length: 0))
            insertNewline(nil)
        } else if fence.closerFollowsOpeningLine {
            let lineEnding = updated.substring(with: NSRange(location: contentEnd, length: end - contentEnd))
            markdownContainer?.applyStructuredReplacements(
                [(range: NSRange(location: end, length: 0), replacement: lineEnding)],
                selectedRangeAfterEdit: NSRange(location: end, length: 0),
                recordsSelectionUndo: false
            )
        } else {
            let body = NSRange(location: end, length: 0)
            setSelectedRange(body)
            scrollRangeToVisible(body)
        }
    }

    private func fenceBeingCompleted(in range: NSRange)
        -> (token: NSRange, lineStart: Int, closerFollowsOpeningLine: Bool)? {
        let caret = selectedRange().location
        guard let context = CodeFenceLanguageCompletion.infoStringContext(in: string, caretLocation: caret),
              context.range.location == range.location,
              let container = markdownContainer else { return nil }
        let source = string as NSString
        var start = 0
        var end = 0
        var contentEnd = 0
        source.getLineStart(&start, end: &end, contentsEnd: &contentEnd, for: NSRange(location: caret, length: 0))
        if let origin = renderedFenceOrigin(at: start) {
            guard origin == start else { return nil }
            // Edits in the opener can shift or alter the closing delimiter.
            // Check the next line in the live source before inserting space.
            var followingEnd = end
            source.getLineStart(nil, end: nil, contentsEnd: &followingEnd, for: NSRange(location: end, length: 0))
            let opening = source.substring(with: NSRange(location: start, length: contentEnd - start))
            let following = source.substring(with: NSRange(location: end, length: max(0, followingEnd - end)))
            let closes = MarkdownParser.fenceOpener(inLine: opening).map { MarkdownParser.isFenceCloser(
                following,
                forOpener: $0
            ) } ?? false
            return (context.range, start, closes)
        }
        guard let fence = container.currentParsedDocument(source: string).blocks.first(where: { isFenceOpening(
            $0,
            at: start
        ) }) else { return nil }
        return (context.range, start, fence.trailingMarkupRange?.location == end)
    }

    /// Auto-shows the completion list while typing a fence language or a
    /// `:emoji` shortcode, once at least one character has been entered (a bare
    /// ``` or `:` alone doesn't pop a list). No-op otherwise and during IME
    /// composition. Safe after every insertion — it shows/updates the standard
    /// completion panel without mutating text itself.
    func autoCompleteMarkupTokenIfNeeded() {
        guard !hasMarkedText() else { return }
        let caret = selectedRange().location
        let fencePrefix = fenceLanguageCompletion(at: caret)?.prefix
        let emojiPrefix = (EditorPreferences.emojiAutocomplete() && !caretIsInLiteralContext(at: caret))
            ? EmojiShortcodeCompletion.context(in: string, caretLocation: caret)?.prefix
            : nil
        if fencePrefix?.isEmpty == false || emojiPrefix?.isEmpty == false {
            complete(nil)
        }
    }
}
