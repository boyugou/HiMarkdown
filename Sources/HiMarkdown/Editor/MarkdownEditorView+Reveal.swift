import Foundation

extension MarkdownEditorView {
    func consumePendingReveal(in view: MarkdownTextViewContainer) {
        guard let range = WorkspaceRevealStore.shared.consume(for: documentURL) else { return }
        DispatchQueue.main.async { [weak view] in
            view?.scrollToRange(range, selectsRange: true)
        }
    }
}
