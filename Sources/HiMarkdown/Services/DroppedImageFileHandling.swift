import Foundation

enum DroppedImageFileHandling {
    enum Decision: Equatable {
        case ignore
        case promptForSave
        case importFiles([URL])
    }

    static func decision(
        for urls: [URL],
        documentURL: URL?,
        behavior: ImageInsertBehavior = .copyToAssetsFolder
    ) -> Decision {
        let imageURLs = urls.filter { $0.isFileURL && MarkdownImageImporter.isImageURL($0) }
        guard !imageURLs.isEmpty else {
            return .ignore
        }

        // Only the copy behaviors need an on-disk anchor; base64 embedding and
        // in-place references work for an unsaved document.
        if documentURL == nil, behavior.requiresDocumentAnchor {
            return .promptForSave
        }

        return .importFiles(imageURLs)
    }
}
