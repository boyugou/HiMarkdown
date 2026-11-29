import Foundation

struct DocumentRevertController {
    private let loadDocument: (URL) throws -> MarkdownDocument
    private let confirmRevert: (MarkdownDocument) -> Bool
    private let fileExists: (URL) -> Bool

    init(
        loadDocument: @escaping (URL) throws -> MarkdownDocument,
        confirmRevert: @escaping (MarkdownDocument) -> Bool = { _ in true },
        fileExists: @escaping (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) {
        self.loadDocument = loadDocument
        self.confirmRevert = confirmRevert
        self.fileExists = fileExists
    }

    func revertedDocument(from document: MarkdownDocument) throws -> MarkdownDocument {
        guard !document.isDirty || confirmRevert(document) else {
            return document
        }

        guard let url = document.fileURL else {
            var reverted = document
            reverted.text = document.savedText
            reverted.savedText = document.savedText
            reverted.lineEnding = LineEnding.detect(in: document.savedText)
            return reverted
        }

        guard fileExists(url) else {
            return .empty
        }

        return try loadDocument(url)
    }
}
