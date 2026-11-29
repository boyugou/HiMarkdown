import Foundation

@MainActor
struct DocumentReplacementController {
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

    func canReplace(_ document: MarkdownDocument) -> Bool {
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
}
