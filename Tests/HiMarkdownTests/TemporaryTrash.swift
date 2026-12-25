import Foundation

/// A Trash in a temporary folder. Tests never use the one of the person at this Mac. The app
/// knows a Trash by the name of its folder.
final class TemporaryTrash: FileManager, @unchecked Sendable {
    let directory: URL
    /// A network volume can have none.
    var isMissing = false

    init(in folder: URL) {
        directory = folder.appendingPathComponent(".Trash")
        super.init()
    }

    override func trashItem(
        at url: URL, resultingItemURL place: AutoreleasingUnsafeMutablePointer<NSURL?>?
    ) throws {
        guard !isMissing else { throw CocoaError(.featureUnsupported) }
        try createDirectory(at: directory, withIntermediateDirectories: true)
        // Something of the same name can be there already.
        let trashed = directory.appendingPathComponent("\(UUID().uuidString) \(url.lastPathComponent)")
        try moveItem(at: url, to: trashed)
        place?.pointee = trashed as NSURL
    }

    /// The files and folders in it, without what is in those.
    var items: [URL] { (try? contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] }

    func empty() throws { try removeItem(at: directory) }
}
