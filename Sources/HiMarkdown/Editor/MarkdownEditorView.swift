import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    typealias Coordinator = MarkdownEditorCoordinator

    @Binding var text: String
    var documentURL: URL?
    var documentSessionID: UUID?
    var openDocumentSessionIDs: Set<UUID>
    var lineEnding: LineEnding = .none
    var renderSettings: EditorRenderSettings = .default
    var syntaxOptions: MarkdownSyntaxOptions = .default
    var behaviorOptions: EditorBehaviorOptions = .default
    var layoutOptions: EditorLayoutOptions = .default
    var onTableContextAvailabilityChanged: (Bool) -> Void = { _ in }
    var onTaskContextAvailabilityChanged: (Bool) -> Void = { _ in }
    var onCodeBlockContextAvailabilityChanged: (Bool) -> Void = { _ in }
    var onEditorFocusChanged: (MarkdownEditorFocus) -> Void = { _ in }

    func makeNSView(context: Context) -> MarkdownTextViewContainer {
        let view = MarkdownTextViewContainer()
        view.installDocumentSession(documentSessionID)
        view.textView.delegate = context.coordinator
        view.documentURL = documentURL
        view.preferredLineEnding = lineEnding
        view.renderSettings = renderSettings
        view.syntaxOptions = syntaxOptions
        view.applyBehaviorOptions(behaviorOptions)
        view.applyLayoutOptions(layoutOptions)
        applyContextAvailabilityCallbacks(to: view)
        // The fresh container has no layout width yet; the first `layout()`
        // pass renders at the real column width, so rendering here too would
        // pay the full parse+render twice on every document open.
        if view.bounds.width <= 0 {
            view.updateTextAwaitingFirstLayout(text)
        } else {
            view.updateText(text)
        }
        context.coordinator.publishSelectionAfterDocumentChange(in: view)
        consumePendingReveal(in: view)
        return view
    }

    func updateNSView(_ nsView: MarkdownTextViewContainer, context: Context) {
        nsView.installDocumentSession(documentSessionID)
        // Keep outgoing callbacks on their original session, and read the live
        // binding after behavior changes that may synchronously commit a cell.
        context.coordinator.installTextBinding($text)
        nsView.documentURL = documentURL
        nsView.preferredLineEnding = lineEnding
        nsView.renderSettings = renderSettings
        nsView.syntaxOptions = syntaxOptions
        nsView.applyBehaviorOptions(behaviorOptions)
        nsView.applyLayoutOptions(layoutOptions)
        applyContextAvailabilityCallbacks(to: nsView)
        // Defer the markdown styling pass: tab-switches and document binding
        // changes hand the editor the new text immediately and let the render
        // scheduler put styling on the next tick (~16 ms). Doing it inline
        // synchronously cost ~100 ms per swap on 30+ KB docs.
        let changedDocument = nsView.isChangingDocumentTab
        nsView.updateTextDeferringRender(context.coordinator.currentText)
        nsView.discardClosedDocumentSessions(keeping: openDocumentSessionIDs)
        if changedDocument { context.coordinator.publishSelectionAfterDocumentChange(in: nsView) }
        consumePendingReveal(in: nsView)
    }

    func makeCoordinator() -> Coordinator {
        MarkdownEditorCoordinator(text: $text)
    }
}
