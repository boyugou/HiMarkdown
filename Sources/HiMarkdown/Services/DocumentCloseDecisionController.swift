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

    /// Defer discards until all decisions are known. An open cell draft
    /// needs a decision even while the document's saved text is unchanged.
    func shouldCloseAll(_ documents: [MarkdownDocument]) -> Bool {
        var discards: [MarkdownDocument] = []
        for document in documents where document.needsUserSaveDecision || document.sessionID == pendingEditDocumentID {
            switch promptForUnsavedChanges(document) {
            case .save:
                guard saveDocument(document) else { return false }
            case .discard:
                discards.append(document)
            case .cancel:
                return false
            }
        }

        for document in discards {
            guard discardDocument(document) else { return false }
        }

        return true
    }
}
