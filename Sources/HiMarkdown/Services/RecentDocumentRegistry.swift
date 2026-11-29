import AppKit

@MainActor
struct RecentDocumentRegistry {
    private let noteRecentDocumentURL: (URL) -> Void
    private let clearRecentDocuments: () -> Void

    init(
        noteRecentDocumentURL: @escaping (URL) -> Void = { NSDocumentController.shared.noteNewRecentDocumentURL($0) },
        clearRecentDocuments: @escaping () -> Void = { NSDocumentController.shared.clearRecentDocuments(nil) }
    ) {
        self.noteRecentDocumentURL = noteRecentDocumentURL
        self.clearRecentDocuments = clearRecentDocuments
    }

    func remember(_ url: URL) {
        noteRecentDocumentURL(url)
    }

    func clear() {
        clearRecentDocuments()
    }
}
