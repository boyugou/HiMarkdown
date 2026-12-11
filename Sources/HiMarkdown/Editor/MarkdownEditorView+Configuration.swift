extension MarkdownEditorView {
    func applyConfiguration(to view: MarkdownTextViewContainer) {
        view.documentURL = documentURL
        view.workspaceImageAccess = workspaceImageAccess
        view.localImages.onFolderAccessNeeded = onImageFolderAccessNeeded
        view.preferredLineEnding = lineEnding
        view.renderSettings = renderSettings
        view.syntaxOptions = syntaxOptions
        view.applyBehaviorOptions(behaviorOptions)
        view.applyLayoutOptions(layoutOptions)
        applyContextAvailabilityCallbacks(to: view)
    }
}
