import Foundation

struct DocumentAutoSaveResult: Sendable {
    let document: MarkdownDocument?
    let alert: AppAlertPresentation?
    let externalChange: ExternalChangeWarning?

    init(document: MarkdownDocument?, alert: AppAlertPresentation?, externalChange: ExternalChangeWarning? = nil) {
        self.document = document
        self.alert = alert
        self.externalChange = externalChange
    }
}

struct DocumentAutoSaveController {
    private let documentSaveController: DocumentSaveController
    /// Resolves the on-disk destination for an untitled document. Receives the
    /// document so the path can be keyed off its `sessionID`, giving one untitled
    /// document ONE stable autosave file across ticks (see
    /// `UntitledDocumentAutosaveDestination.url(forSessionID:)`).
    private let untitledAutosaveURL: (MarkdownDocument) throws -> URL?

    init(
        saveDocument: @escaping (inout MarkdownDocument, URL) throws -> Void,
        untitledAutosaveURL: @escaping (MarkdownDocument) throws -> URL? = { _ in nil }
    ) {
        documentSaveController = DocumentSaveController(saveDocument: saveDocument)
        self.untitledAutosaveURL = untitledAutosaveURL
    }

    func autoSave(_ document: MarkdownDocument) -> DocumentAutoSaveResult {
        let url: URL
        do {
            guard let destinationURL = try autosaveURL(for: document) else {
                return DocumentAutoSaveResult(document: nil, alert: nil)
            }
            url = destinationURL
        } catch {
            return DocumentAutoSaveResult(
                document: nil,
                alert: .documentError(
                    "Could not prepare autosave for \(document.displayName): \(error.localizedDescription)"
                )
            )
        }

        var savedDocument = document
        let shouldPreserveUntitledIdentity = document.fileURL == nil || document.isAutosavedUntitled
        let result = documentSaveController.save(&savedDocument, to: url)

        guard result.didSave else {
            return DocumentAutoSaveResult(document: nil, alert: result.alert, externalChange: result.externalChange)
        }

        if shouldPreserveUntitledIdentity {
            savedDocument.displayName = document.displayName
            savedDocument.isAutosavedUntitled = true
        } else {
            savedDocument.isAutosavedUntitled = false
        }

        return DocumentAutoSaveResult(document: savedDocument, alert: nil)
    }

    private func autosaveURL(for document: MarkdownDocument) throws -> URL? {
        if let fileURL = document.fileURL {
            return fileURL
        }

        return try untitledAutosaveURL(document)
    }

    func shouldApply(_ savedDocument: MarkdownDocument, to currentDocument: MarkdownDocument) -> Bool {
        guard currentDocument.sessionID == savedDocument.sessionID,
              currentDocument.text.isLiterallyEqual(to: savedDocument.text) else {
            return false
        }

        if savedDocument.isAutosavedUntitled, currentDocument.fileURL == nil {
            return true
        }

        return currentDocument.fileURL == savedDocument.fileURL
    }
}
