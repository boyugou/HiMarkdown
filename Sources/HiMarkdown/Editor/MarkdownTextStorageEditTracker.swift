import AppKit

/// Bumps the container's `textVersion` whenever the editor's text storage's
/// characters are edited — covers EVERY mutation path, including AppKit's
/// internal undo/redo and cut/paste that bypass NSTextViewDelegate hooks. The
/// tracker is the NSTextStorage's delegate; NSTextLayoutManager observes the
/// storage separately (via NSTextContentStorage), so taking the delegate slot
/// here does not disturb layout.
///
/// `editedMask` is checked for `.editedCharacters` so we only count actual
/// content changes, not pure attribute edits the renderer itself performs
/// during a re-style pass.
///
/// It listens before the storage fixes attributes. Fixing the paragraph style
/// extends the edited range to the end of the paragraph, and text that was
/// there before would then count as typed.
@MainActor
final class MarkdownTextStorageEditTracker: NSObject, NSTextStorageDelegate {
    private weak var container: MarkdownTextViewContainer?

    init(container: MarkdownTextViewContainer) {
        self.container = container
    }

    nonisolated func textStorage(
        _ textStorage: NSTextStorage,
        willProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        // NSTextStorage edits normally arrive on the main thread (AppKit
        // contract), but tests and future background import paths can call the
        // delegate from elsewhere. Keep the synchronous hot path for AppKit and
        // hop back to the main queue for anything else instead of trapping.
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                sourceDidChange(editedRange, delta: delta)
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.sourceDidChange(editedRange, delta: delta)
                }
            }
        }
    }

    private func sourceDidChange(_ editedRange: NSRange, delta: Int) {
        guard let container else { return }
        container.textVersion &+= 1
        let view = container.textView
        if container.isApplyingExternalUpdate || container.sourceCodeMode || view.isPerformingPaste
            || view.isPerformingDrop || container.structuredHistoryManager != nil {
            container.tableSourceInput = .init()
        } else if container.isApplyingStructuredEdit {
            container.tableSourceInput.editEnd = container.tableSourceInput.navigationTarget
        } else {
            container.tableSourceInput.editEnd = container.tableSourceInput.isTyping ? NSMaxRange(editedRange) : nil
        }
        container.footnoteHistory.sourceDidChange(editedRange: editedRange, delta: delta)
        container.remapPendingReparseRange(forEditedRange: editedRange, delta: delta)
        container.cancelTableCellEditorAfterForeignEdit()
    }
}
