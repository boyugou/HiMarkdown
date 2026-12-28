import AppKit
import SwiftUI

final class MarkdownEditorCoordinator: NSObject, NSTextViewDelegate {
    private var text: Binding<String>
    private var pendingAffectedRange: NSRange?
    private var lastPostedSelectionLocation: Int?
    private var lastPostedSelectionStats: SelectionStatistics?
    /// Whether the pending change inserts several lines (a paste) or removes a pairing delimiter.
    private var pendingEditReachesOtherLines = false

    init(text: Binding<String>) {
        self.text = text
    }

    func installTextBinding(_ text: Binding<String>) {
        self.text = text
    }

    var currentText: String { text.wrappedValue }

    func undoManager(for view: NSTextView) -> UndoManager? {
        view.hiMarkdownContainer?.activeEditorTab?.undoManager
    }

    @MainActor
    func publishSelectionAfterDocumentChange(in container: MarkdownTextViewContainer) {
        let sessionID = container.installedDocumentSessionID
        DispatchQueue.main.async { [weak self, weak container] in
            guard let self, let container, container.installedDocumentSessionID == sessionID else { return }
            lastPostedSelectionLocation = nil
            lastPostedSelectionStats = nil
            container.updateCommandContextForCurrentSelection()
            publishSelection(in: container.textView)
        }
    }

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else {
            return
        }

        guard let container = textView.hiMarkdownContainer else {
            text.wrappedValue = textView.string
            return
        }
        guard !container.isApplyingExternalUpdate else { return }
        if let pendingAffectedRange {
            container.recordPendingSourceEdit(
                affectedRange: pendingAffectedRange, reachesOtherLines: pendingEditReachesOtherLines
            )
        }
        let editLocation = pendingAffectedRange?.location ?? textView.selectedRange().location
        pendingAffectedRange = nil
        pendingEditReachesOtherLines = false

        // Keep reparse bookkeeping for every native mutation. The enclosing
        // command publishes the final source and selection together.
        guard !container.isApplyingStructuredEdit,
              (textView as? MarkdownTextView)?.formattedComposition == nil else {
            container.pendingInlineFormat = nil
            return
        }
        if !textView.hasMarkedText(), container.encloseTextInPendingFormat() { return }
        text.wrappedValue = textView.string
        container.renderAfterTextChange(at: editLocation)
        container.scheduleTypewriterRecenter()
        container.updateCommandContextForCurrentSelection()
    }

    @MainActor
    func structuredEditDidFinish(in textView: NSTextView, textChanged: Bool) {
        guard let container = textView.hiMarkdownContainer else { return }
        if textChanged { text.wrappedValue = textView.string }
        if container.textView.activeTableCellField == nil { container.scheduleTypewriterRecenter() }
        container.updateCommandContextForCurrentSelection()
        publishSelection(in: textView)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              let container = textView.hiMarkdownContainer else {
            return
        }

        guard !container.isApplyingRendering,
              !container.isApplyingExternalUpdate,
              !container.isApplyingStructuredEdit else {
            return
        }

        container.releasePendingInlineFormatIfCaretMoved()
        (textView as? MarkdownTextView)?.wikilinkNames.update(isWriting: false)
        if (textView as? MarkdownTextView)?.normalizeParagraphSeparatorCaretIfNeeded() == true {
            return
        }

        if let editor = textView as? MarkdownTextView, !editor.isAdjustingCaretAcrossConcealedRuns,
           editor.jumpOverGeneratedBlockIfInside(forward: true) {
            return
        }

        if (textView as? MarkdownTextView)?.normalizeFrozenBlockMarkupCaretIfNeeded() == true {
            return
        }

        if (textView as? MarkdownTextView)?.normalizeFrozenTableCaretIfNeeded() == true {
            return
        }

        // Selection-change rendering is owned by the container's own
        // didChangeSelection observer; scheduling it here too rendered twice
        // per caret move (twice SYNCHRONOUSLY on the math-block path).
        container.scheduleTypewriterRecenter()
        (textView as? MarkdownTextView)?.updateTableToolbar()
        container.updateCommandContextForCurrentSelection()
        publishSelection(in: textView)
    }

    @MainActor
    private func publishSelection(in textView: NSTextView) {
        let selectionLocation = MarkdownSelectedRangeResolver.notificationLocation(
            from: textView.selectedRanges.map(\.rangeValue),
            sourceLength: (textView.string as NSString).length
        )
        // The posting text view rides as the notification object so receivers
        // can filter by window: these are app-global posts, and without the
        // identity a second window's status bar and outline displayed the
        // first window's selection. Payloads move to userInfo.
        if selectionLocation != lastPostedSelectionLocation {
            lastPostedSelectionLocation = selectionLocation
            NotificationCenter.default.post(
                name: .hiMarkdownSelectionDidChange,
                object: textView,
                userInfo: [SelectionNotificationKey.location: NSNumber(value: selectionLocation)]
            )
        }

        let selectionStats = SelectionStatistics.from(
            fullText: textView.string as NSString,
            ranges: textView.selectedRanges.map(\.rangeValue)
        )
        if selectionStats != lastPostedSelectionStats {
            lastPostedSelectionStats = selectionStats
            NotificationCenter.default.post(
                name: .hiMarkdownSelectionStatsDidChange,
                object: textView,
                userInfo: [SelectionNotificationKey.statistics: selectionStats]
            )
        }
    }

    /// Whether an edit removes a delimiter that text on another line of its paragraph may have
    /// paired with. The planner sees only the text after the edit, where the delimiter is gone.
    static func removalCouplesPairing(in text: String, affectedRange: NSRange) -> Bool {
        guard affectedRange.length > 0 else { return false }
        let ns = text as NSString
        guard NSMaxRange(affectedRange) <= ns.length else { return false }
        let removed = ns.substring(with: affectedRange)
        return removed.contains("`") || removed.contains("*")
            || removed.contains("_") || removed.contains("$")
    }

    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        guard let container = textView.hiMarkdownContainer else {
            pendingAffectedRange = affectedCharRange
            return true
        }
        guard !container.isApplyingExternalUpdate else { return true }

        guard !container.isApplyingStructuredEdit else {
            pendingAffectedRange = affectedCharRange
            return true
        }

        if replacementString?.isEmpty == true,
           container.deleteListItemCode(in: affectedCharRange)
           || container.deleteFormattedText(in: affectedCharRange) { return false }
        if let replacementString,
           container.replaceSelectedLines(in: affectedCharRange, with: replacementString) { return false }
        if let replacementString, replacementString != "\n",
           container.repairInlineCodeTextChange(in: affectedCharRange, replacement: replacementString)
           || container.replaceFormattedSelection(in: affectedCharRange, with: replacementString) {
            return false
        }

        // A lone "\n" reaching this delegate is treated as Return (fence
        // close/exit, list/quote continuation): IME commits and accessibility
        // inputs insert their Return via `insertText` rather than the
        // `insertNewline` command path. PASTE is the exception — pasting a
        // one-newline clipboard must insert exactly that newline, not run
        // marker continuation as if the key were pressed.
        let isPastingNewline = (textView as? MarkdownTextView)?.isPerformingPaste == true
        guard replacementString == "\n", !isPastingNewline, !textView.hasMarkedText() else {
            pendingAffectedRange = affectedCharRange
            pendingEditReachesOtherLines = MarkdownTextViewContainer.insertSpansMultipleLines(replacementString ?? "")
                || Self.removalCouplesPairing(in: textView.string, affectedRange: affectedCharRange)
            return true
        }

        let handled = container.applyTableOfContentsReturnEdit(in: affectedCharRange)
            || container.applySetextHeadingReturnEdit(in: affectedCharRange)
            || container.applyReturnEdit(in: affectedCharRange)
            || container.applyParagraphBreakReturnEdit(in: affectedCharRange, requiresInlineFormatting: true)
            || container.applySingleReturnOverPendingEmphasisPair(in: affectedCharRange)
        pendingAffectedRange = handled ? nil : affectedCharRange
        return !handled
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let container = textView.hiMarkdownContainer else {
            return false
        }

        // During IME composition (marked text), every structured edit below
        // must stand down: a Return/Tab/backspace interception mid-composition
        // would edit around the marked range and corrupt the composed input.
        // In practice IMEs consume these keys themselves; this mirrors the
        // `hasMarkedText` gates on the insertText typing path.
        guard !textView.hasMarkedText() else {
            return false
        }
        // Return, Delete and the arrow keys are not text to format.
        container.pendingInlineFormat = nil

        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            return container.handleTabCommand(isBackward: false)
        }

        if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            return container.handleTabCommand(isBackward: true)
        }

        if commandSelector == #selector(NSResponder.insertLineBreak(_:)) {
            return container.applyHardLineBreakEdit()
        }

        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            return container.exitActiveMathBlockOnEscape()
        }

        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            guard let selectedRange = container.singleSelectedRange() else {
                return false
            }
            return container.handleReturnCommand(selectedRange: selectedRange)
        }

        if commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
            return container.handleCommandReturnCommand(selectedRange: container.singleSelectedRange())
        }

        if commandSelector == #selector(NSResponder.deleteBackward(_:)) {
            return container.removeEmptyTableOfContentsContinuation()
                || container.handleRenderedBlockDeletion(forward: false)
                || container.moveAcrossSetextHeadingBoundary(forward: false)
                || container.applyHardLineBreakBackwardDeletionEdit()
                || container.applyEmptyMarkupPairDeletionEdit()
                || container.applyListMarkerBackspaceEdit()
                || container.applyQuoteOrHeadingMarkerBackspaceEdit()
                || container.joinLineToPrevious()
        }

        if commandSelector == #selector(NSResponder.deleteForward(_:)) {
            return container.handleRenderedBlockDeletion(forward: true)
                || container.moveAcrossSetextHeadingBoundary(forward: true)
                || container.applyEmptyMarkupPairForwardDeletionEdit()
                || container.joinNextLine()
        }

        if commandSelector == #selector(NSResponder.deleteToEndOfLine(_:))
            || commandSelector == #selector(NSResponder.deleteToEndOfParagraph(_:)) {
            return container.deleteLineBreakAtCaret()
        }

        if commandSelector == #selector(NSResponder.deleteToBeginningOfLine(_:))
            || commandSelector == #selector(NSResponder.deleteToBeginningOfParagraph(_:)) {
            return container.removeBlockMarkerAtCaret()
        }

        if commandSelector == #selector(NSResponder.deleteWordBackward(_:)) {
            return container.removeEmptyTableOfContentsContinuation()
                || container.handleRenderedBlockDeletion(forward: false, crossesBlankLines: true)
                || container.moveAcrossSetextHeadingBoundary(forward: false)
                || container.removeBlockMarkerAtCaret()
                || container.deleteDisplayedWord(forward: false)
        }

        if commandSelector == #selector(NSResponder.deleteWordForward(_:)) {
            return container.handleRenderedBlockDeletion(forward: true, crossesBlankLines: true)
                || container.moveAcrossSetextHeadingBoundary(forward: true)
                || container.joinNextLine(onlyAcrossMarkup: true)
                || container.deleteDisplayedWord(forward: true)
        }

        return false
    }

    /// Strips spelling, grammar, and correction matches that land inside a
    /// Markdown code span, fenced/indented code block, or math block. NSTextView
    /// calls this after the system spell checker reports results; returning a
    /// filtered list suppresses the red underlines on identifiers, function
    /// names, and other non-prose tokens.
    func textView(
        _ view: NSTextView,
        didCheckTextIn range: NSRange,
        types checkingTypes: NSTextCheckingTypes,
        options: [NSSpellChecker.OptionKey: Any] = [:],
        results: [NSTextCheckingResult],
        orthography: NSOrthography,
        wordCount: Int
    ) -> [NSTextCheckingResult] {
        guard let container = view.hiMarkdownContainer,
              let document = container.lastRenderedDocument else {
            return results
        }
        let suppress: NSTextCheckingResult.CheckingType = [.spelling, .grammar, .correction]
        let codeRanges = MarkdownCodeRangeIndex(document: document)
        return results.filter { result in
            // Keep non-spelling matches (dashes, links, quotes…) untouched.
            guard suppress.contains(result.resultType) else { return true }
            return !codeRanges.containsEntirely(result.range)
        }
    }
}

private extension NSTextView {
    var hiMarkdownContainer: MarkdownTextViewContainer? {
        enclosingScrollView?.superview as? MarkdownTextViewContainer
    }
}
