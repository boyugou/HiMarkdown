import Foundation

struct RecoveryDraftRestoreResult {
    let documents: [MarkdownDocument]
    let alert: AppAlertPresentation?

    var document: MarkdownDocument? {
        documents.first
    }

    init(documents: [MarkdownDocument], alert: AppAlertPresentation?) {
        self.documents = documents
        self.alert = alert
    }

    init(document: MarkdownDocument?, alert: AppAlertPresentation?) {
        self.init(documents: document.map { [$0] } ?? [], alert: alert)
    }
}

struct RecoveryDraftController {
    private let storeDraft: (MarkdownDocument) throws -> Void
    private let loadDrafts: () throws -> [RecoveredMarkdownDraft]

    init(
        storeDraft: @escaping (MarkdownDocument) throws -> Void,
        loadDrafts: @escaping () throws -> [RecoveredMarkdownDraft]
    ) {
        self.storeDraft = storeDraft
        self.loadDrafts = loadDrafts
    }

    init(store: CrashRecoveryStore) {
        self.init(
            storeDraft: store.storeRecoveryDraft,
            loadDrafts: store.loadAllRecoveryDrafts
        )
    }

    func persistRecoveryDraft(for document: MarkdownDocument) -> AppAlertPresentation? {
        do {
            try storeDraft(document)
            return nil
        } catch {
            return .crashRecoveryError(
                "Could not update the crash recovery draft. \(error.localizedDescription)"
            )
        }
    }

    func restoreRecoveryDraftsIfAvailable() -> RecoveryDraftRestoreResult {
        do {
            return RecoveryDraftRestoreResult(
                documents: try loadDrafts().map { $0.restoredDocument() },
                alert: nil
            )
        } catch {
            return RecoveryDraftRestoreResult(
                documents: [],
                alert: .crashRecoveryError(
                    "Could not restore the crash recovery drafts. \(error.localizedDescription)"
                )
            )
        }
    }
}
