import Foundation

struct DiscardedDocumentCleanupController {
    private let fileManager: FileManager
    private let clearRecoveryDraft: (UUID) throws -> Void
    private let shouldRemoveAutosavedUntitledFile: (URL) -> Bool

    init(
        fileManager: FileManager = .default,
        clearRecoveryDraft: @escaping (UUID) throws -> Void,
        shouldRemoveAutosavedUntitledFile: @escaping (URL) -> Bool = UntitledDocumentAutosaveDestination
            .isDefaultAutosaveURL
    ) {
        self.fileManager = fileManager
        self.clearRecoveryDraft = clearRecoveryDraft
        self.shouldRemoveAutosavedUntitledFile = shouldRemoveAutosavedUntitledFile
    }

    init(crashRecoveryStore: CrashRecoveryStore) {
        self.init(clearRecoveryDraft: crashRecoveryStore.clearRecoveryDraft(sessionID:))
    }

    func cleanupAfterDiscarding(_ document: MarkdownDocument) -> AppAlertPresentation? {
        do {
            if document.isAutosavedUntitled,
               let fileURL = document.fileURL,
               shouldRemoveAutosavedUntitledFile(fileURL),
               fileManager.fileExists(atPath: fileURL.path) {
                try fileManager.removeItem(at: fileURL)
            }

            try clearRecoveryDraft(document.sessionID)
            return nil
        } catch {
            return .documentError("Could not discard \(document.displayName) cleanly. \(error.localizedDescription)")
        }
    }
}
