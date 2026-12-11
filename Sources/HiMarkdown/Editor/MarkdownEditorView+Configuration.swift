import SwiftUI

extension MarkdownEditorView {
    func configure(_ view: MarkdownTextViewContainer) {
        view.localImages.onFolderAccessNeeded = onImageFolderAccessNeeded
        view.documentURL = documentURL
        view.workspaceImageAccess = workspaceImageAccess
        view.preferredLineEnding = lineEnding
        view.renderSettings = renderSettings
        view.syntaxOptions = syntaxOptions
        view.applyBehaviorOptions(behaviorOptions)
        view.applyLayoutOptions(layoutOptions)
        applyContextAvailabilityCallbacks(to: view)
        view.openLocalDocumentLink = onOpenLocalDocumentLink
    }
}
