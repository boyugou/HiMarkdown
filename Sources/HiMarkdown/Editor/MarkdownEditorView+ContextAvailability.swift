extension MarkdownEditorView {
    func applyContextAvailabilityCallbacks(to view: MarkdownTextViewContainer) {
        view.tableContextAvailabilityChanged = onTableContextAvailabilityChanged
        view.taskContextAvailabilityChanged = onTaskContextAvailabilityChanged
        view.codeBlockContextAvailabilityChanged = onCodeBlockContextAvailabilityChanged
        view.formatAvailabilityChanged = onFormatAvailabilityChanged
        view.editorFocusChanged = onEditorFocusChanged
    }
}
