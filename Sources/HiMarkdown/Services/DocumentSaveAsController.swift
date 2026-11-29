import Foundation

struct DocumentSaveAsController {
    private let documentSaveController: DocumentSaveController

    init(saveDocument: @escaping (inout MarkdownDocument, URL) throws -> Void) {
        documentSaveController = DocumentSaveController(saveDocument: saveDocument)
    }

    func saveAs(_ document: inout MarkdownDocument, selectedURL: URL) -> DocumentSaveResult {
        let resolvedURL = MarkdownSaveURLResolver.saveURL(for: selectedURL)
        return documentSaveController.save(&document, to: resolvedURL)
    }
}
