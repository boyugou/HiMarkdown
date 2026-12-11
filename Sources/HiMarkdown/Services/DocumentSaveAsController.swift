import Foundation

struct DocumentSaveAsController {
    private let documentSaveController: DocumentSaveController

    init(saveDocument: @escaping (inout MarkdownDocument, URL) throws -> Void) {
        documentSaveController = DocumentSaveController(saveDocument: saveDocument)
    }

    func saveAs(_ document: inout MarkdownDocument, selectedURL: URL) -> DocumentSaveResult {
        let resolvedURL = MarkdownSaveURLResolver.saveURL(for: selectedURL)
        var copy = document
        let result = documentSaveController.save(&copy, to: resolvedURL)
        if result.didSave { document = copy }
        return result
    }
}
