import Foundation

struct DocumentSaveResult {
    let didSave: Bool
    let alert: AppAlertPresentation?
}

struct DocumentSaveController {
    private let saveDocument: (inout MarkdownDocument, URL) throws -> Void

    init(saveDocument: @escaping (inout MarkdownDocument, URL) throws -> Void) {
        self.saveDocument = saveDocument
    }

    func save(_ document: inout MarkdownDocument, to url: URL) -> DocumentSaveResult {
        do {
            try saveDocument(&document, url)
            return DocumentSaveResult(didSave: true, alert: nil)
        } catch {
            return DocumentSaveResult(
                didSave: false,
                alert: .documentError(saveErrorMessage(for: error, fileName: url.lastPathComponent))
            )
        }
    }

    private func saveErrorMessage(for error: Error, fileName: String) -> String {
        if (error as? MarkdownFileService.FileError) == .externalModificationDetected {
            return "\(fileName) changed on disk after you opened it. Hi Markdown did not overwrite the external changes. Use Save As to keep your local edits in a new file, or choose Revert to Saved to reload the disk version."
        }

        if (error as? MarkdownFileService.FileError) == .externalDeletionDetected {
            return "\(fileName) was deleted on disk after you opened it. Hi Markdown did not recreate or overwrite that path. Use Save As to keep your local edits in a new Markdown file, or choose Revert to Saved to discard the local edits."
        }

        return "Could not save \(fileName): \(error.localizedDescription)"
    }
}
