import Foundation

@MainActor
struct DocumentCloseDecisionController {
    private let pendingEditDocumentID: UUID?
    private let promptForUnsavedChanges: @MainActor (MarkdownDocument) -> UnsavedChangesDecision
    private let saveDocument: @MainActor (MarkdownDocument) -> Bool
    private let discardDocument: @MainActor (MarkdownDocument) -> Bool

    init(
        pendingEditDocumentID: UUID? = nil,
        promptForUnsavedChanges: @escaping @MainActor (MarkdownDocument) -> UnsavedChangesDecision,
        saveDocument: @escaping @MainActor (MarkdownDocument) -> Bool,
        discardDocument: @escaping @MainActor (MarkdownDocument) -> Bool = { _ in true }
    ) {
        self.pendingEditDocumentID = pendingEditDocumentID
        self.promptForUnsavedChanges = promptForUnsavedChanges
        self.saveDocument = saveDocument
        self.discardDocument = discardDocument
    }

    func shouldClose(_ document: MarkdownDocument) -> Bool {
        shouldCloseAll([document])
    }

    func shouldCloseAll(_ documents: [MarkdownDocument]) -> Bool {
        closePlan(for: documents)?.applyDiscards() == true
    }

    /// Saves can run as the user chooses them. Collect discards for the caller
    /// to apply only once every tab or window in the close request agrees.
    func closePlan(for documents: [MarkdownDocument]) -> DocumentClosePlan? {
        var discards: [MarkdownDocument] = []
        for document in documents where document.needsUserSaveDecision || document.sessionID == pendingEditDocumentID {
            switch promptForUnsavedChanges(document) {
            case .save:
                guard saveDocument(document) else { return nil }
            case .discard:
                discards.append(document)
            case .cancel:
                return nil
            }
        }

        return DocumentClosePlan(discards: discards, discardDocument: discardDocument)
    }
}

@MainActor
struct DocumentClosePlan {
    fileprivate let discards: [MarkdownDocument]
    fileprivate let discardDocument: @MainActor (MarkdownDocument) -> Bool

    func applyDiscards() -> Bool {
        for document in discards {
            guard discardDocument(document) else { return false }
        }

        return true
    }
}
