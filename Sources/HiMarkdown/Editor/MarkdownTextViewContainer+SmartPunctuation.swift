import AppKit

extension MarkdownTextViewContainer {
    /// Applies a smart-punctuation substitution for a single typed character
    /// (curly quotes, `--` → en dash) when the preference is on and the caret
    /// is not in a code or math context. Returns true when it handled the insertion.
    func applySmartPunctuationEdit(typed: String, replacementRange: NSRange) -> Bool {
        guard UserDefaults.standard.bool(forKey: EditorPreferences.smartPunctuationKey),
              typed.count == 1 else {
            return false
        }
        let ns = textView.string as NSString
        let caret = replacementRange.location
        let preferEmDashes = UserDefaults.standard.bool(forKey: EditorPreferences.preferEmDashesKey)
        guard let sub = SmartPunctuation.substitution(
                  forTyped: typed,
                  in: ns,
                  at: caret,
                  preferEmDashes: preferEmDashes
              ),
              !caretIsInLiteralTypingContext(caret) else { return false }
        let replaceStart = caret - sub.replaceLengthBeforeCaret
        guard replaceStart >= 0 else { return false }
        let editRange = NSRange(location: replaceStart, length: sub.replaceLengthBeforeCaret + replacementRange.length)
        let caretAfter = replaceStart + (sub.replacement as NSString).length
        // No action name: smart punctuation rides the typing-coalescing flow,
        // so undo removes it together with the surrounding keystrokes.
        apply(
            replacementString: sub.replacement,
            replacementRange: editRange,
            selectedRangeAfterEdit: NSRange(location: caretAfter, length: 0)
        )
        return true
    }
}
