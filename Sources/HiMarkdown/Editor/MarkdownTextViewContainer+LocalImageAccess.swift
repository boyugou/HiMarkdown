import AppKit

struct WorkspaceImageAccess: Equatable {
    let folderURL: URL?
    /// A fresh grant can have the same URL as the previous one.
    let revision: UInt64

    func contains(_ file: URL) -> Bool {
        guard let folderURL, folderURL.isFileURL, file.isFileURL else { return false }
        let root = folderURL.standardizedFileURL.pathComponents
        let target = file.standardizedFileURL.pathComponents
        return target.count > root.count && target.starts(with: root)
    }
}

struct LocalImageAccessState {
    var workspace: WorkspaceImageAccess?
    var encounteredDenial = false
    var deniedImageLocation: Int?
    var deniedImageFolder: URL?
    var reportedSessionID: UUID?
    var onFolderAccessNeeded: ((UUID?, URL?) -> Void)?
    var fileAccess = SecurityScopedFileAccess()
    var bookmarks = SecurityScopedBookmarkStore()
    var rememberedFolders: [URL: URL?] = [:]
    var reportedDenial: Bool { deniedImageFolder != nil }

    mutating func rememberedFolder(for image: URL) -> URL? {
        let directory = image.deletingLastPathComponent().standardizedFileURL
        if let cached = rememberedFolders[directory] { return cached }
        let resolved = bookmarks.enclosingFolderAccessURL(for: image)
        rememberedFolders[directory] = .some(resolved)
        return resolved
    }
}

extension MarkdownTextViewContainer {
    var workspaceImageAccess: WorkspaceImageAccess? {
        get { localImages.workspace }
        set {
            guard localImages.workspace != newValue else { return }
            localImages.workspace = newValue
            renderer.imageCache.removeFileImages()
            lastRenderedSnapshot = nil
            scheduleMarkdownRendering(preservingSelection: true)
        }
    }

    func configureLocalImageLoading() {
        renderer.localImageLoader = { [weak self] url, cache in
            guard let self else { return cache.load(at: url) }
            var result: MarkdownLocalImageLoadResult
            let workspaceFolder = self.workspaceImageAccess.flatMap { $0.contains(url) ? $0.folderURL : nil }
            if let workspaceFolder {
                result = self.localImages.fileAccess.withAccess(to: workspaceFolder) { cache.load(at: url) }
            } else {
                result = cache.load(at: url)
            }
            if case .permissionDenied = result, let folder = self.localImages.rememberedFolder(for: url) {
                // A restored workspace URL can lack a working scope even
                // when a newly resolved grant has the same path.
                result = self.localImages.fileAccess.withAccess(to: folder) { cache.load(at: url) }
            }
            if case .permissionDenied = result { self.localImages.encounteredDenial = true }
            return result
        }
    }

    func reportLocalImageAccessAfterRendering() {
        let session = installedDocumentSessionID
        let previousFolder = localImages.deniedImageFolder
        let length = sourceTextStorage.length
        var deniedLocation: Int?
        var deniedFolder: URL?
        // The blocked image usually keeps its position across selection and
        // local edits. Rescan only when its existing marker is gone.
        if let previousLocation = localImages.deniedImageLocation, previousLocation < length,
           let folder = sourceTextStorage.attribute(
               .hiMarkdownImageNeedsFolderAccess, at: previousLocation, effectiveRange: nil
           ) as? URL {
            deniedLocation = previousLocation
            deniedFolder = folder
        } else if localImages.encounteredDenial || previousFolder != nil, length > 0 {
            sourceTextStorage.enumerateAttribute(
                .hiMarkdownImageNeedsFolderAccess,
                in: NSRange(location: 0, length: length),
                options: .longestEffectiveRangeNotRequired
            ) { value, range, stop in
                if let folder = value as? URL {
                    deniedLocation = range.location
                    deniedFolder = folder
                    stop.pointee = true
                }
            }
        }
        localImages.deniedImageLocation = deniedLocation
        localImages.deniedImageFolder = deniedFolder
        guard previousFolder != deniedFolder || localImages.reportedSessionID != session else { return }
        localImages.reportedSessionID = session
        // SwiftUI may still be updating the representable. Keep the deferred
        // notice bound to both the tab and the current denied folder.
        let folder = deniedFolder
        DispatchQueue.main.async { [weak self] in
            guard let self, self.installedDocumentSessionID == session,
                  self.localImages.deniedImageFolder == folder else { return }
            self.localImages.onFolderAccessNeeded?(session, folder)
        }
    }
}
