import Foundation

struct ExternalChangeWorkspaceScanOutcome {
    let document: MarkdownDocument
    let result: ExternalChangeCheckResult?
    let error: Error?

    var alert: AppAlertPresentation? {
        result?.alert
    }

    static func alert(
        document: MarkdownDocument,
        result: ExternalChangeCheckResult
    ) -> ExternalChangeWorkspaceScanOutcome {
        ExternalChangeWorkspaceScanOutcome(document: document, result: result, error: nil)
    }

    static func failure(document: MarkdownDocument, error: Error) -> ExternalChangeWorkspaceScanOutcome {
        ExternalChangeWorkspaceScanOutcome(document: document, result: nil, error: error)
    }
}

/// Scans all open tabs for on-disk changes while preserving per-tab warning
/// fingerprints. The caller supplies documents in the desired attention order
/// (usually active tab first, then the remaining open tabs).
struct ExternalChangeWorkspaceScanner {
    private let checkDocument: (MarkdownDocument, ExternalChangeWarning?) throws -> ExternalChangeCheckResult

    init(checkDocument: @escaping (MarkdownDocument, ExternalChangeWarning?) throws -> ExternalChangeCheckResult) {
        self.checkDocument = checkDocument
    }

    init(controller: ExternalChangeController) {
        self.init { document, lastWarning in
            try controller.check(document: document, lastWarning: lastWarning)
        }
    }

    func scan(
        documents: [MarkdownDocument],
        warningState: inout ExternalChangeWarningState
    ) -> ExternalChangeWorkspaceScanOutcome? {
        for document in documents {
            do {
                let result = try checkDocument(document, warningState.warning(for: document))
                warningState.record(result, for: document)
                if result.alert != nil {
                    return .alert(document: document, result: result)
                }
            } catch {
                return .failure(document: document, error: error)
            }
        }
        return nil
    }
}
