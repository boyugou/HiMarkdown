import Foundation

struct SavedDocumentCleanupController {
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

    func cleanupAfterSuccessfulSave(
        previousDocument: MarkdownDocument, savedURL: URL?
    ) -> AppAlertPresentation? {
        do {
            if previousDocument.isAutosavedUntitled,
               let fileURL = previousDocument.fileURL,
               let savedURL,
               fileURL.canonicalDocumentPath != savedURL.canonicalDocumentPath,
               shouldRemoveAutosavedUntitledFile(fileURL),
               fileManager.fileExists(atPath: fileURL.path) {
                try fileManager.removeItem(at: fileURL)
            }

            try clearRecoveryDraft(previousDocument.sessionID)
            return nil
        } catch {
            return .documentError(
                "Saved \(previousDocument.displayName), but could not clear its local recovery draft. \(error.localizedDescription)"
            )
        }
    }
}
