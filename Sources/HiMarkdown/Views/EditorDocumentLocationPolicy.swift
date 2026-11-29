import Foundation

enum EditorDocumentLocationPolicy {
    static func documentURL(for document: MarkdownDocument) -> URL? {
        guard !document.isAutosavedUntitled else {
            return nil
        }

        return document.fileURL
    }
}
