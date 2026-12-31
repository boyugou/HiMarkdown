import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    typealias Coordinator = MarkdownEditorCoordinator

    @Binding var text: String
    var documentURL: URL?
    var documentSessionID: UUID?
    var newDocumentFocusRequest: MarkdownNewDocumentFocusRequest?
    var openDocumentSessionIDs: Set<UUID>
    var documentPositions: EditorDocumentPositions?
    var workspaceReveal: WorkspaceRevealRequest?
    var onOpenLocalDocumentLink: ((URL, String?) -> Bool)?
    var folderLinks: FolderLinkActions?
    var workspaceImageAccess: WorkspaceImageAccess?
    var onImageFolderAccessNeeded: (UUID?, URL?) -> Void = { _, _ in }
    var onOpenImageFolder: (URL) -> Void = { _ in }
    var lineEnding: LineEnding = .none
    var renderSettings: EditorRenderSettings = .default
    var syntaxOptions: MarkdownSyntaxOptions = .default
    var behaviorOptions: EditorBehaviorOptions = .default
    var layoutOptions: EditorLayoutOptions = .default
    var onTableContextAvailabilityChanged: (Bool) -> Void = { _ in }
    var onTaskContextAvailabilityChanged: (Bool) -> Void = { _ in }
    var onCodeBlockContextAvailabilityChanged: (Bool) -> Void = { _ in }
    var onFormatAvailabilityChanged: (MarkdownFormatAvailability) -> Void = { _ in }
    var onEditorFocusChanged: (MarkdownEditorFocus) -> Void = { _ in }

    func makeNSView(context: Context) -> MarkdownTextViewContainer {
        let view = MarkdownTextViewContainer()
        view.installDocumentSession(documentSessionID)
        view.textView.delegate = context.coordinator
        configure(view)
        // Let the first layout pass style a new buffer at its actual column width.
        if view.bounds.width <= 0 {
            view.updateTextAwaitingFirstLayout(text)
        } else {
            view.updateText(text)
        }
        context.coordinator.publishSelectionAfterDocumentChange(in: view)
        view.scheduleWorkspaceReveal(workspaceReveal)
        view.updateNewDocumentFocusRequest(newDocumentFocusRequest)
        return view
    }

    func updateNSView(_ nsView: MarkdownTextViewContainer, context: Context) {
        updateEditor(nsView, coordinator: context.coordinator)
    }

    func makeCoordinator() -> Coordinator {
        MarkdownEditorCoordinator(text: $text)
    }
}
