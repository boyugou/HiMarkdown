import AppKit

extension MarkdownTableCellField {
    /// A row can be tall because of another column. Keep this cell's text
    /// vertically centered as the grid draws it, including while typing grows
    /// or shrinks its wrapped content. Only this small field is laid out.
    func alignEditorContent(_ editor: NSTextView) {
        guard let cell = cell as? MarkdownTableCellFieldCell,
              let manager = editor.layoutManager,
              let container = editor.textContainer else { return }
        manager.ensureLayout(for: container)
        let usedHeight = manager.usedRect(for: container).height
        let textHeight = usedHeight > 0 ? usedHeight : manager.defaultLineHeight(for: editor.font ?? .systemFont(ofSize: 15))
        let availableHeight = bounds.height - cell.textInset.height * 2
        // NSTextView floors the origin to whole points. Round explicitly so a
        // fractional grid scale does not bias every edited cell upward.
        let inset = NSSize(width: 0, height: max(0, (availableHeight - textHeight) / 2).rounded())
        if editor.textContainerInset != inset { editor.textContainerInset = inset }
    }

    func controlTextDidChange(_ notification: Notification) {
        if let editor = currentEditor() as? NSTextView { alignEditorContent(editor) }
    }
}
