import AppKit

extension MarkdownTextViewContainer {
    /// Holds source publication and caret feedback until all native replacements
    /// in one command, including a nested numbering repair, are complete.
    func withStructuredEdit(_ edit: () -> Void) {
        let ownsEdit = beginStructuredEdit()
        defer { if ownsEdit { finishStructuredEdit() } }
        edit()
    }

    func beginStructuredEdit() -> Bool {
        guard structuredEditStart == nil else { return false }
        structuredEditStart = (textVersion, textView.selectedRanges)
        return true
    }

    func finishStructuredEdit() {
        guard let start = structuredEditStart else { return }
        if start.version != textVersion {
            renderAfterTextChange(at: textView.selectedRange().location)
        } else if start.selection != textView.selectedRanges {
            renderAfterSelectionChange()
        }
        structuredEditStart = nil
        let textChanged = start.version != textVersion
        guard textChanged || start.selection != textView.selectedRanges else { return }
        (textView.delegate as? MarkdownEditorCoordinator)?.structuredEditDidFinish(
            in: textView,
            textChanged: textChanged
        )
    }
}
