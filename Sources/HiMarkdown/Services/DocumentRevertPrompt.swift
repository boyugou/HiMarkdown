import AppKit

@MainActor
struct DocumentRevertPrompt {
    private let presentPrompt: @MainActor (MarkdownDocument, DocumentRevertPromptPresentation) -> Bool
    private let fileExists: (URL) -> Bool

    init(
        presentPrompt: @escaping @MainActor (MarkdownDocument, DocumentRevertPromptPresentation) -> Bool = DocumentRevertPrompt.presentDefaultPrompt,
        fileExists: @escaping (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) {
        self.presentPrompt = presentPrompt
        self.fileExists = fileExists
    }

    func shouldRevert(_ document: MarkdownDocument) -> Bool {
        guard document.isDirty else {
            return true
        }

        let presentation = DocumentRevertPromptPresentation(
            document: document,
            fileExists: document.fileURL.map(fileExists) ?? true
        )
        return presentPrompt(document, presentation)
    }

    private static func presentDefaultPrompt(
        for document: MarkdownDocument,
        presentation: DocumentRevertPromptPresentation
    ) -> Bool {
        let alert = NSAlert()
        alert.messageText = presentation.message
        alert.informativeText = presentation.informativeText
        alert.alertStyle = presentation.alertStyle
        alert.addButton(withTitle: presentation.confirmButtonTitle)
        alert.addButton(withTitle: presentation.cancelButtonTitle)

        return alert.runModal() == .alertFirstButtonReturn
    }
}
