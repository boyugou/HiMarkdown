import AppKit

enum UnsavedChangesDecision: Equatable {
    case save
    case discard
    case cancel
}

@MainActor
struct UnsavedChangesPrompt {
    private let presentPrompt: @MainActor (MarkdownDocument) -> UnsavedChangesDecision

    init(
        presentPrompt: @escaping @MainActor (MarkdownDocument) -> UnsavedChangesDecision = UnsavedChangesPrompt
            .presentDefaultPrompt
    ) {
        self.presentPrompt = presentPrompt
    }

    func decision(for document: MarkdownDocument, hasPendingEdit: Bool = false) -> UnsavedChangesDecision {
        guard hasPendingEdit || document.needsUserSaveDecision else {
            return .discard
        }

        return presentPrompt(document)
    }

    private static func presentDefaultPrompt(for document: MarkdownDocument) -> UnsavedChangesDecision {
        let presentation = UnsavedChangesPromptPresentation(document: document)
        let alert = NSAlert()
        alert.messageText = presentation.message
        alert.informativeText = presentation.informativeText
        alert.alertStyle = presentation.alertStyle
        alert.addButton(withTitle: presentation.saveButtonTitle)
        alert.addButton(withTitle: presentation.discardButtonTitle)
        alert.addButton(withTitle: presentation.cancelButtonTitle)

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .save
        case .alertSecondButtonReturn:
            return .discard
        default:
            return .cancel
        }
    }
}
