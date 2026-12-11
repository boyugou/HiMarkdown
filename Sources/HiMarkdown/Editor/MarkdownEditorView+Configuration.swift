extension MarkdownEditorView {
    func configureEditor(_ view: MarkdownTextViewContainer) {
        view.documentURL = documentURL
        view.preferredLineEnding = lineEnding
        view.renderSettings = renderSettings
        view.syntaxOptions = syntaxOptions
        view.applyBehaviorOptions(behaviorOptions)
        view.applyLayoutOptions(layoutOptions)
        view.tableContextAvailabilityChanged = onTableContextAvailabilityChanged
        view.taskContextAvailabilityChanged = onTaskContextAvailabilityChanged
        view.codeBlockContextAvailabilityChanged = onCodeBlockContextAvailabilityChanged
        view.editorFocusChanged = onEditorFocusChanged
    }
}
