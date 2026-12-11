import Foundation

struct DocumentSaveResult {
    let didSave: Bool
    let alert: AppAlertPresentation?
    let externalChange: ExternalChangeWarning?
}

struct DocumentSaveController {
    private let saveDocument: (inout MarkdownDocument, URL) throws -> Void

    init(saveDocument: @escaping (inout MarkdownDocument, URL) throws -> Void) {
        self.saveDocument = saveDocument
    }

    func save(_ document: inout MarkdownDocument, to url: URL) -> DocumentSaveResult {
        do {
            try saveDocument(&document, url)
            return DocumentSaveResult(didSave: true, alert: nil, externalChange: nil)
        } catch {
            if let fileError = error as? MarkdownFileService.FileError,
               let sourceURL = document.fileURL,
               sourceURL.canonicalDocumentPath == url.canonicalDocumentPath {
                // The write validated the original path, but does not carry
                // metadata for the outside version. A later scan can supply it.
                let fingerprint = ExternalFileFingerprint(
                    exists: fileError == .externalModificationDetected,
                    modificationDate: nil,
                    fileSize: nil
                )
                return DocumentSaveResult(
                    didSave: false, alert: nil,
                    externalChange: ExternalChangeWarning(url: sourceURL, fingerprint: fingerprint)
                )
            }
            return DocumentSaveResult(
                didSave: false,
                alert: .documentError("Could not save \(url.lastPathComponent): \(error.localizedDescription)"),
                externalChange: nil
            )
        }
    }
}
