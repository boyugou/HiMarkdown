import Foundation

/// Runs an autosave disk write off the main actor. Wraps a `DocumentAutoSaveController`
/// whose write closure resolves the destination and writes through
/// `SecurityScopedSaveAccess` — the same path `DocumentAccessService.autoSave`
/// takes — so the debounced per-keystroke autosave no longer stalls the main
/// thread on `Data.write(...)` for a large document.
///
/// `@unchecked Sendable`: the wrapped controller and its closures do only
/// thread-safe security-scoped file IO (see `SecurityScopedSaveAccess`), and
/// `AutoSaveScheduler` confines every call to a single serial IO queue, so no
/// two autosaves run concurrently and the main actor never races them.
struct BackgroundAutoSaveWriter: @unchecked Sendable {
    private let controller: DocumentAutoSaveController

    init(
        saveAccess: SecurityScopedSaveAccess,
        saveFile: @escaping (inout MarkdownDocument, URL) throws -> Void,
        untitledAutosaveURL: @escaping (MarkdownDocument) throws -> URL?
    ) {
        controller = DocumentAutoSaveController(
            saveDocument: { document, url in
                try saveAccess.write(to: url) { targetURL in
                    try saveFile(&document, targetURL)
                }
            },
            untitledAutosaveURL: untitledAutosaveURL
        )
    }

    /// Writes `document` to its autosave destination and returns the saved
    /// document (or `nil`) plus any alert to surface. Safe to call off the main
    /// actor.
    func autoSave(_ document: MarkdownDocument) -> DocumentAutoSaveResult {
        controller.autoSave(document)
    }

    /// Whether a completed autosave result still matches the tab it belongs to
    /// (by session ID and unchanged text), so its saved metadata can be applied.
    /// Mirrors `DocumentAutoSaveController.shouldApply`.
    func shouldApply(_ savedDocument: MarkdownDocument, to currentDocument: MarkdownDocument) -> Bool {
        controller.shouldApply(savedDocument, to: currentDocument)
    }
}
