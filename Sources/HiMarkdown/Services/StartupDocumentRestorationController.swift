import Foundation

struct StartupDocumentRestorationResult {
    let documents: [MarkdownDocument]
    let alert: AppAlertPresentation?

    var document: MarkdownDocument? {
        documents.first
    }
}

struct StartupDocumentRestorationController {
    private let shouldRestoreLastDocument: () -> Bool
    private let recentDocumentURLs: () -> [URL]
    private let restoreRecoveryDraft: () -> RecoveryDraftRestoreResult
    private let openDocument: (URL) -> DocumentOpenResult

    init(
        shouldRestoreLastDocument: @escaping () -> Bool,
        recentDocumentURLs: @escaping () -> [URL],
        restoreRecoveryDraft: @escaping () -> RecoveryDraftRestoreResult,
        openDocument: @escaping (URL) -> DocumentOpenResult
    ) {
        self.shouldRestoreLastDocument = shouldRestoreLastDocument
        self.recentDocumentURLs = recentDocumentURLs
        self.restoreRecoveryDraft = restoreRecoveryDraft
        self.openDocument = openDocument
    }

    init(
        recoveryDraftController: RecoveryDraftController,
        documentOpenController: DocumentOpenController,
        recentDocumentsStore: RecentDocumentsStore = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.init(
            shouldRestoreLastDocument: {
                defaults.object(forKey: EditorPreferences.restoreLastDocumentKey) as? Bool
                    ?? EditorPreferences.defaultRestoreLastDocument
            },
            recentDocumentURLs: { recentDocumentsStore.urls },
            restoreRecoveryDraft: recoveryDraftController.restoreRecoveryDraftsIfAvailable,
            openDocument: documentOpenController.open
        )
    }

    func restoreStartupDocument() -> StartupDocumentRestorationResult {
        let recoveryResult = restoreRecoveryDraft()
        if !recoveryResult.documents.isEmpty || recoveryResult.alert != nil {
            return StartupDocumentRestorationResult(
                documents: recoveryResult.documents,
                alert: recoveryResult.alert
            )
        }

        guard shouldRestoreLastDocument() else {
            return StartupDocumentRestorationResult(documents: [], alert: nil)
        }

        var firstAlert: AppAlertPresentation?
        for recentURL in recentDocumentURLs() {
            let openResult = openDocument(recentURL)
            if openResult.document != nil {
                return StartupDocumentRestorationResult(
                    documents: openResult.document.map { [$0] } ?? [],
                    alert: openResult.alert
                )
            }
            firstAlert = firstAlert ?? openResult.alert
        }

        return StartupDocumentRestorationResult(documents: [], alert: firstAlert)
    }
}
