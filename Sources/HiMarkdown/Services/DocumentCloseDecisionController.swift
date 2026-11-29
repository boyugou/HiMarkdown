import Foundation

@MainActor
struct DocumentCloseDecisionController {
    private let promptForUnsavedChanges: @MainActor (MarkdownDocument) -> UnsavedChangesDecision
    private let saveDocument: @MainActor () -> Bool
    private let discardDocument: @MainActor (MarkdownDocument) -> Bool

    init(
        promptForUnsavedChanges: @escaping @MainActor (MarkdownDocument) -> UnsavedChangesDecision,
        saveDocument: @escaping @MainActor () -> Bool,
        discardDocument: @escaping @MainActor (MarkdownDocument) -> Bool = { _ in true }
    ) {
        self.promptForUnsavedChanges = promptForUnsavedChanges
        self.saveDocument = saveDocument
        self.discardDocument = discardDocument
    }

    func shouldClose(_ document: MarkdownDocument) -> Bool {
        guard document.needsUserSaveDecision else {
            return true
        }

        switch promptForUnsavedChanges(document) {
        case .discard:
            return discardDocument(document)
        case .save:
            return saveDocument()
        case .cancel:
            return false
        }
    }

    /// Asks about every document that needs a decision before acting on any
    /// discard: cancelling a later prompt must leave earlier documents, their
    /// recovery drafts, and their autosave files exactly as they were. Saves run as
    /// they are chosen, since saving destroys nothing.
    func shouldCloseAll(
        _ documents: [MarkdownDocument],
        prepareDocumentForDecision: @MainActor (MarkdownDocument) -> Void
    ) -> Bool {
        var discards: [MarkdownDocument] = []
        for document in documents where document.needsUserSaveDecision {
            prepareDocumentForDecision(document)
            switch promptForUnsavedChanges(document) {
            case .save:
                guard saveDocument() else { return false }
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
