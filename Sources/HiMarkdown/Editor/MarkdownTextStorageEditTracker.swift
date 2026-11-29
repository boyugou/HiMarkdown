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
@MainActor
final class MarkdownTextStorageEditTracker: NSObject, NSTextStorageDelegate {
    private weak var container: MarkdownTextViewContainer?

    init(container: MarkdownTextViewContainer) {
        self.container = container
    }

    nonisolated func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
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
                container?.textVersion &+= 1
                container?.remapPendingReparseRange(forEditedRange: editedRange, delta: delta)
                container?.cancelTableCellEditorAfterForeignEdit()
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.container?.textVersion &+= 1
                    self?.container?.remapPendingReparseRange(forEditedRange: editedRange, delta: delta)
                    self?.container?.cancelTableCellEditorAfterForeignEdit()
                }
            }
        }
    }
}
