import AppKit

extension MarkdownTextView {
    /// The active markup-aware completion at the caret: a code-fence language
    /// info-string, or an in-progress `:emoji` shortcode. `nil` when neither
    /// applies, so AppKit's default (spelling) completion takes over.
    private func activeMarkupCompletion() -> (range: NSRange, matches: [String])? {
        let caret = selectedRange().location
        if let fence = CodeFenceLanguageCompletion.infoStringContext(in: string, caretLocation: caret) {
            return (fence.range, CodeFenceLanguageCompletion.matches(forPrefix: fence.prefix))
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
        let intoBody = Self.shouldEnterBodyAfterFenceCompletion(
            movement: movement,
            isFinal: isFinal,
            caretInFenceInfoString: CodeFenceLanguageCompletion.infoStringContext(
                in: string, caretLocation: selectedRange().location
            ) != nil
        )
        super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: isFinal)
        if intoBody {
            insertNewline(nil)
        }
    }

    /// True when a completion accepted via Return lands on a fence info-string —
    /// the case where the user wants the caret to drop into the code body rather
    /// than sit at the end of the (now complete) language token. Pure so the
    /// AppKit override stays a thin wrapper.
    static func shouldEnterBodyAfterFenceCompletion(
        movement: Int,
        isFinal: Bool,
        caretInFenceInfoString: Bool
    ) -> Bool {
        isFinal && caretInFenceInfoString && movement == NSTextMovement.return.rawValue
    }

    /// Auto-shows the completion list while typing a fence language or a
    /// `:emoji` shortcode, once at least one character has been entered (a bare
    /// ``` or `:` alone doesn't pop a list). No-op otherwise and during IME
    /// composition. Safe after every insertion — it shows/updates the standard
    /// completion panel without mutating text itself.
    func autoCompleteMarkupTokenIfNeeded() {
        guard !hasMarkedText() else { return }
        let caret = selectedRange().location
        let fencePrefix = CodeFenceLanguageCompletion.infoStringContext(in: string, caretLocation: caret)?.prefix
        let emojiPrefix = (EditorPreferences.emojiAutocomplete() && !caretIsInLiteralContext(at: caret))
            ? EmojiShortcodeCompletion.context(in: string, caretLocation: caret)?.prefix
            : nil
        if fencePrefix?.isEmpty == false || emojiPrefix?.isEmpty == false {
            complete(nil)
        }
    }
}
