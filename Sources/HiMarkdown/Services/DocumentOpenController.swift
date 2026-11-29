import Foundation

struct DocumentOpenResult {
    let document: MarkdownDocument?
    let alert: AppAlertPresentation?
}

struct DocumentOpenController {
    private let loadDocument: (URL) throws -> MarkdownDocument

    init(loadDocument: @escaping (URL) throws -> MarkdownDocument) {
        self.loadDocument = loadDocument
    }

    func open(_ url: URL) -> DocumentOpenResult {
        do {
            return DocumentOpenResult(document: try loadDocument(url), alert: nil)
        } catch {
            return DocumentOpenResult(
                document: nil,
                alert: .documentError("Could not open \(url.lastPathComponent): \(error.localizedDescription)")
            )
        }
    }
}
