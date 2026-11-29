import Foundation

enum DocumentSaveDestination: Equatable {
    case save(URL)
    case saveAs
}

struct DocumentSaveDestinationPolicy {
    func destination(for document: MarkdownDocument) -> DocumentSaveDestination {
        guard !document.isAutosavedUntitled, let fileURL = document.fileURL else {
            return .saveAs
        }

        return .save(fileURL)
    }
}
