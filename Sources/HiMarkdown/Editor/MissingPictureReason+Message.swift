import Foundation
import MarkdownRender

extension MissingPictureReason {
    /// What the page says about it. Nil while the picture can still come.
    var message: String? {
        switch self {
        case .notFound(let path): String(format: L("Not found: %@"), path)
        case .notAPicture: L("This file is not an image.")
        case .needsFolderAccess: L("Open the folder containing the image to show it.")
        case .needsSavedDocument: L("Save the document to show images from its folder.")
        case .noAddress: L("The image has no address.")
        case .notLoaded(let host): String(format: L("Could not be loaded from %@."), host)
        case .remotePicturesOff: L("Remote images are turned off in Settings.")
        case .loading: nil
        }
    }
}
