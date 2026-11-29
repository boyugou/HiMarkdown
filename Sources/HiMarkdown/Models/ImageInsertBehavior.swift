import Foundation

/// What happens to an image file when it is dropped or inserted into a document,
/// persisted under `EditorPreferences.imageInsertBehaviorKey`.
///
/// The default copies the file into the document's sibling assets folder.
/// Alternatives copy it into the document's own folder, reference the original
/// file in place without copying, or embed it inline as a base64 `data:` URL for
/// a fully self-contained document. Base64 embedding is offered for portability
/// (small images, sharing a single file); it inflates the source by ~33% per
/// image, so it is not the default — many large embedded images make the
/// document large, with the usual large-document editing cost.
enum ImageInsertBehavior: String, CaseIterable, Identifiable {
    case copyToAssetsFolder
    case copyToDocumentFolder
    case referenceInPlace
    case embedAsBase64

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .copyToAssetsFolder: return L("Copy to the assets folder")
        case .copyToDocumentFolder: return L("Copy next to the document")
        case .referenceInPlace: return L("Reference the file in place")
        case .embedAsBase64: return L("Embed inline as base64")
        }
    }

    /// True when the behavior writes the image next to the document and so needs
    /// a saved document for the on-disk anchor. Base64 embedding is
    /// self-contained, and an in-place reference points at the existing source
    /// file, so both produce valid markup for an as-yet-unsaved document.
    var requiresDocumentAnchor: Bool {
        switch self {
        case .copyToAssetsFolder, .copyToDocumentFolder: return true
        case .referenceInPlace, .embedAsBase64: return false
        }
    }
}
