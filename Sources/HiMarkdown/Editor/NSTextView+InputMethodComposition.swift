import AppKit
import MarkdownRender

extension NSTextView {
    /// Accepts an in-progress input-method composition as typed before the app edits
    /// text itself, and tells the input method to drop its own composition state.
    /// AppKit unmarks the text view when an edit lands, but the input method keeps
    /// composing and would re-send the same letters with its next keystroke. The
    /// iOS editor commits first for the same reason.
    func commitInputMethodComposition() {
        guard hasMarkedText() else { return }
        inputContext?.discardMarkedText()
        unmarkText()
    }

    /// A pending replacement has no undo entry. Restore the text that the
    /// previous action's ranges refer to before AppKit replays that action.
    func discardReplacementForHistory() {
        guard hasMarkedText() else { return }
        setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: markedRange())
        inputContext?.discardMarkedText()
    }

    /// Undo should only record the finished replacement, never an intermediate
    /// spelling or the restoration of the original selection after Escape.
    func withoutCompositionUndo(_ update: () -> Void) {
        let history = undoManager
        let restore = history?.isUndoRegistrationEnabled == true
        if restore { history?.disableUndoRegistration() }
        defer { if restore { history?.enableUndoRegistration() } }
        update()
    }
}

/// A marked range may shrink or expand while the input method converts
/// syllables. The cell field and the document must agree on what it replaces.
struct MarkdownMarkedReplacement {
    let originalSource: NSString
    let originalSelection: NSRange
    var originalRange: NSRange
    var provisionalParagraph: MarkdownBlockEdit?

    init(source: String, selection: NSRange, replacing range: NSRange) {
        // A field editor can expose a live NSMutableString. Bridging straight
        // back to NSString would let the marked text overwrite this snapshot.
        originalSource = NSString(string: source)
        originalSelection = selection
        originalRange = range
    }

    var originalText: String {
        originalSource.substring(with: originalRange)
    }

    private func draft(in storage: NSTextStorage) -> NSRange {
        let start: Int
        if let paragraph = provisionalParagraph {
            start = paragraph.selectedRangeAfterEdit.location
        } else {
            start = originalRange.location
        }
        let length = storage.length - (originalSource.length - originalRange.length) - addedLength
        return NSRange(location: start, length: length)
    }

    /// Reconversion can take a character on either side of the marked text.
    /// Remember the source it replaces separately from the selection Undo
    /// must restore. A temporary paragraph cannot extend into a drawn block.
    mutating func include(_ target: NSRange, in storage: NSTextStorage) -> Bool {
        if target.location == NSNotFound { return true }
        let current = draft(in: storage)
        guard MarkdownSelectionRangeValidator.isValid(current, sourceLength: storage.length),
              MarkdownSelectionRangeValidator.isValid(target, sourceLength: storage.length) else { return false }
        let left = max(0, current.location - target.location)
        let right = max(0, NSMaxRange(target) - NSMaxRange(current))
        if left == 0, right == 0 { return true }
        guard addedLength == 0, target.location <= NSMaxRange(current), NSMaxRange(target) >= current.location
        else { return false }
        let expanded = NSRange(location: originalRange.location - left, length: originalRange.length + left + right)
        guard Range(expanded, in: originalSource as String) != nil else { return false }
        originalRange = expanded
        return true
    }

    var addedLength: Int {
        if let paragraph = provisionalParagraph { return paragraph.replacementString.utf16.count }
        return 0
    }

    @MainActor
    func restore(_ original: String, over draft: NSRange, in view: NSTextView, storage: NSTextStorage) {
        let temporary = NSRange(location: originalRange.location, length: draft.length + addedLength)
        storage.replaceCharacters(in: temporary, with: original)
        view.didChangeText()
        view.setSelectedRange(originalSelection)
    }

    /// An input method can convert a single syllable, leaving the rest of
    /// the draft outside its new marked range. The whole draft still belongs
    /// to this one replacement and must disappear on Undo.
    func resolved(
        _ replacement: String?, replacing range: NSRange, marked: NSRange, in storage: NSTextStorage
    ) -> (draft: NSRange, text: String)? {
        let draft = draft(in: storage)
        let target = range.location == NSNotFound ? marked : range
        guard MarkdownSelectionRangeValidator.isValid(draft, sourceLength: storage.length),
              MarkdownSelectionRangeValidator.isValid(target, sourceLength: storage.length),
              marked.location >= draft.location, NSMaxRange(marked) <= NSMaxRange(draft),
              target.location >= draft.location, NSMaxRange(target) <= NSMaxRange(draft)
        else { return nil }
        // A converted syllable can be the only text still underlined. A
        // cancellation of that mark discards the rest of the draft as well.
        if replacement?.isEmpty != false, target == draft || target == marked { return (draft, originalText) }
        if target == draft, let replacement { return (draft, replacement) }
        let value = (storage.string as NSString).substring(with: draft)
        let local = NSRange(location: target.location - draft.location, length: target.length)
        guard let slice = Range(local, in: value) else { return nil }
        return (draft, value.replacingCharacters(in: slice, with: replacement ?? ""))
    }
}
