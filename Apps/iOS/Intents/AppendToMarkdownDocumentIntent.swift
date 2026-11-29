import AppIntents
import Foundation

/// "Append to a note in Hi Markdown" — adds text to the end of an existing
/// document without opening the app (`openAppWhenRun = false`, matching an
/// automation that should run silently, e.g. a daily-journal Shortcut).
/// Routes through the live editor when the target document is already open
/// (in any window) — see `MarkdownDocumentAppender`.
struct AppendToMarkdownDocumentIntent: AppIntent {
    static var title: LocalizedStringResource { "Append to Markdown Document" }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Document")
    var document: MarkdownDocumentEntity

    @Parameter(title: "Text")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let url = URL(fileURLWithPath: document.id)
        try await MarkdownDocumentAppender.append(text, toDocumentAt: url)
        return .result()
    }
}
