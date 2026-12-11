import Foundation

extension MarkdownEditorView {
    func consumePendingReveal(in view: MarkdownTextViewContainer) {
        guard let range = WorkspaceRevealStore.shared.consume(for: documentURL) else { return }
        let sessionID = documentSessionID
        let url = documentURL
        DispatchQueue.main.async { [weak view] in
            guard let view, view.installedDocumentSessionID == sessionID, view.documentURL == url else { return }
            view.scrollToRange(range, selectsRange: true)
        }
    }
}
