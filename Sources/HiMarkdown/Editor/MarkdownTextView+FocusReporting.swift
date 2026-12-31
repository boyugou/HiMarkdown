import AppKit

extension MarkdownTextView {
    // Menu key equivalents (⇧↩ Hard Line Break, ⌘↩ Open Link) intercept
    // before the responder chain, so while the find bar or a table cell
    // field editor has focus they swallowed its keystrokes — the posted
    // command was then dropped by isActiveEditor and the press died.
    // Reporting focus lets the menu enablement track the editor's first-
    // responder state instead of mere window membership.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { markdownContainer?.editorFocusChanged?(.document) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            cancelPendingTableCellOpen()
            markdownContainer?.pendingEmphasisPair = nil
            wikilinkNames.completion.close()
            markdownContainer?.editorFocusChanged?(.elsewhere)
        }
        return resigned
    }
}
