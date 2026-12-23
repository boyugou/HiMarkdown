import AppIntents

/// "Create a note in Hi Markdown" — writes a new document into the local
/// store's root via the same `MyFilesStore` API the My Files browser's own
/// "New Document" action uses. Runs in the background (`openAppWhenRun =
/// false`): creating a note from Shortcuts/Siri shouldn't have to bring the
/// app to the foreground.
struct CreateMarkdownDocumentIntent: AppIntent {
    static var title: LocalizedStringResource { "Create Markdown Document" }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Title")
    var documentTitle: String?

    @Parameter(title: "Content")
    var content: String?

    func perform() async throws -> some IntentResult & ReturnsValue<URL> {
        let store = MyFilesStore()
        let body: String
        if let content, !content.isEmpty {
            body = content.hasSuffix("\n") ? content : content + "\n"
        } else {
            body = MyFilesStore.newNote
        }
        let url = try store.createDocument(
            named: documentTitle ?? "",
            in: MyFilesStore.documentsRoot,
            contents: body
        )
        return .result(value: url)
    }
}
