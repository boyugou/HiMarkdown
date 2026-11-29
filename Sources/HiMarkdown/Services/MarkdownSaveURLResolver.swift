import Foundation
import MarkdownExport

enum MarkdownSaveURLResolver {
    private static let preferredExtension = "md"
    private static let supportedMarkdownExtensions = Set(["md", "markdown", "mdown", "mkd"])

    static func defaultFileName(for document: MarkdownDocument) -> String {
        let name = document.displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        // Untitled documents (no fileURL yet AND still carrying the "Untitled"
        // placeholder display name) borrow the first heading in the body as the
        // Save panel default — so a document opening with "# Project Notes"
        // pre-fills "Project Notes" instead of "Untitled". A user who already
        // named the document keeps that name.
        if document.fileURL == nil,
           isUntitledPlaceholder(name),
           let derived = MarkdownDocumentTitleHeuristic.suggestedTitle(from: document.text) {
            return "\(derived).\(preferredExtension)"
        }

        guard !name.isEmpty else {
            return "Untitled.\(preferredExtension)"
        }

        if supportedMarkdownExtensions.contains(URL(fileURLWithPath: name).pathExtension.lowercased()) {
            return name
        }

        return "\(name).\(preferredExtension)"
    }

    private static func isUntitledPlaceholder(_ name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        return name.isEmpty || stem.lowercased() == "untitled"
    }

    static func saveURL(for selectedURL: URL) -> URL {
        if supportedMarkdownExtensions.contains(selectedURL.pathExtension.lowercased()) {
            return selectedURL
        }

        return selectedURL.appendingPathExtension(preferredExtension)
    }
}
