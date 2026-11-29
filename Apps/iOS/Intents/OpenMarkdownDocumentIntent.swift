import AppIntents
import Foundation

/// "Open a note in Hi Markdown" — brings the app to the foreground
/// (`openAppWhenRun = true`, since opening a document implies wanting to see
/// the editor) and routes through the same `WorkspaceSplitViewController
/// .openDocument(_:)` every other open path (Files, Spotlight, Handoff) uses.
struct OpenMarkdownDocumentIntent: AppIntent {
    static var title: LocalizedStringResource { "Open Markdown Document" }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Document")
    var document: MarkdownDocumentEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        ActiveScene.workspace?.openDocument(URL(fileURLWithPath: document.id))
        return .result()
    }
}
