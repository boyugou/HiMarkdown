import Foundation

extension MarkdownEditorView {
    func consumePendingReveal(in view: MarkdownTextViewContainer) {
        view.scheduleLinkedHeading(linkedHeading)
        guard let range = WorkspaceRevealStore.shared.consume(for: documentURL),
              linkedHeading?.isPending(for: documentSessionID) != true else { return }
        DispatchQueue.main.async { [weak view] in
            view?.scrollToRange(range, selectsRange: true)
        }
    }
}
