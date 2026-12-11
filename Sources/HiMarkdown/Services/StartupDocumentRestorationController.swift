import Foundation

struct StartupDocumentRestorationResult: Sendable {
    enum Source: Equatable, Sendable {
        case recovery
        case recent
    }

    let documents: [MarkdownDocument]
    let alert: AppAlertPresentation?
    let source: Source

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
        recoveryDraftStore: CrashRecoveryStore,
        includeRecentDocument: Bool,
        recentDocumentsStore: RecentDocumentsStore = .shared,
        defaults: UserDefaults = .standard
    ) {
        let recoveryDraftController = RecoveryDraftController(store: recoveryDraftStore)
        let fileLoader = DocumentFileLoader()
        let documentOpenController = DocumentOpenController(loadDocument: { try fileLoader.load($0) })
        self.init(
            shouldRestoreLastDocument: {
                includeRecentDocument && (
                    defaults.object(forKey: EditorPreferences.restoreLastDocumentKey) as? Bool
                        ?? EditorPreferences.defaultRestoreLastDocument
                )
            },
            recentDocumentURLs: { recentDocumentsStore.urls },
            restoreRecoveryDraft: recoveryDraftController.restoreRecoveryDraftsIfAvailable,
            openDocument: documentOpenController.open
        )
    }

    static func restoreInBackground(
        _ makeController: @escaping @Sendable () -> Self
    ) async -> StartupDocumentRestorationResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: makeController().restoreStartupDocument())
            }
        }
    }

    func restoreStartupDocument() -> StartupDocumentRestorationResult {
        let empty = StartupDocumentRestorationResult(documents: [], alert: nil, source: .recovery)
        guard !Task.isCancelled else { return empty }
        let recoveryResult = restoreRecoveryDraft()
        if !recoveryResult.documents.isEmpty || recoveryResult.alert != nil {
            return StartupDocumentRestorationResult(
                documents: recoveryResult.documents,
                alert: recoveryResult.alert,
                source: .recovery
            )
        }

        guard !Task.isCancelled, shouldRestoreLastDocument() else { return empty }

        var firstAlert: AppAlertPresentation?
        for recentURL in recentDocumentURLs() {
            guard !Task.isCancelled else { return empty }
            let openResult = openDocument(recentURL)
            if openResult.document != nil {
                return StartupDocumentRestorationResult(
                    documents: openResult.document.map { [$0] } ?? [],
                    alert: openResult.alert,
                    source: .recent
                )
            }
            firstAlert = firstAlert ?? openResult.alert
        }

        return StartupDocumentRestorationResult(documents: [], alert: firstAlert, source: .recent)
    }
}

/// Loads the launch snapshot once even when several windows appear during
/// the read. A cancelled window leaves the result available for a live one.
@MainActor
final class StartupDocumentRestoreCoordinator {
    static let shared = StartupDocumentRestoreCoordinator()

    private var pending: Task<StartupDocumentRestorationResult, Never>?
    private var didClaimResult = false

    func claimResult(
        _ makeController: @escaping @Sendable () -> StartupDocumentRestorationController,
        waitingFor opens: DocumentOpenRequests? = nil
    ) async -> StartupDocumentRestorationResult? {
        guard !didClaimResult, !Task.isCancelled else { return nil }
        let worker = pending ?? Task {
            await StartupDocumentRestorationController.restoreInBackground(makeController)
        }
        pending = worker
        let result = await worker.value
        if let opens {
            while opens.hasPendingRequests, !Task.isCancelled, !didClaimResult {
                await opens.waitUntilIdle()
            }
        }
        guard !Task.isCancelled, !didClaimResult else { return nil }
        didClaimResult = true
        pending = nil
        return result
    }
}
