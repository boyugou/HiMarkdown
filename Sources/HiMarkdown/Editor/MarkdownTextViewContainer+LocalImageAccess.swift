import AppKit

struct WorkspaceImageAccess: Equatable {
    let folderURL: URL
    /// A fresh grant can have the same URL as the previous one.
    let revision: UInt64

    func contains(_ file: URL) -> Bool {
        guard folderURL.isFileURL, file.isFileURL else { return false }
        let root = folderURL.standardizedFileURL.pathComponents
        let target = file.standardizedFileURL.pathComponents
        return target.count > root.count && target.starts(with: root)
    }
}

struct LocalImageAccessState {
    var workspace: WorkspaceImageAccess?
    var encounteredDenial = false
    var deniedImageLocation: Int?
    var reportedDenial: Bool { deniedImageLocation != nil }
    var reportedSessionID: UUID?
    var onFolderAccessNeeded: ((UUID?, Bool) -> Void)?
    var fileAccess = SecurityScopedFileAccess()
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
            let result: MarkdownLocalImageLoadResult
            if let access = self.workspaceImageAccess, access.contains(url) {
                result = self.localImages.fileAccess.withAccess(to: access.folderURL) { cache.load(at: url) }
            } else {
                result = cache.load(at: url)
            }
            if case .permissionDenied = result { self.localImages.encounteredDenial = true }
            return result
        }
    }

    func reportLocalImageAccessAfterRendering() {
        let session = installedDocumentSessionID
        let previousDenial = localImages.reportedDenial
        let previousLocation = localImages.deniedImageLocation
        let length = sourceTextStorage.length
        // Selection renders and edits after the blocked image normally keep
        // the same marker. Revisit the buffer only if it moved or disappeared.
        if let previousLocation, previousLocation < length,
           sourceTextStorage.attribute(.hiMarkdownImageNeedsFolderAccess, at: previousLocation, effectiveRange: nil) != nil {
            localImages.deniedImageLocation = previousLocation
        } else {
            localImages.deniedImageLocation = nil
            if localImages.encounteredDenial || previousDenial, length > 0 {
                sourceTextStorage.enumerateAttribute(
                    .hiMarkdownImageNeedsFolderAccess,
                    in: NSRange(location: 0, length: length),
                    options: .longestEffectiveRangeNotRequired
                ) { value, range, stop in
                    if value != nil {
                        localImages.deniedImageLocation = range.location
                        stop.pointee = true
                    }
                }
            }
        }
        let needsFolder = localImages.reportedDenial
        guard previousDenial != needsFolder || localImages.reportedSessionID != session else { return }
        localImages.reportedSessionID = session
        // A Representable update may render synchronously. Publish after
        // SwiftUI has finished updating, and keep late notices in their tab.
        let requiresAccess = needsFolder
        DispatchQueue.main.async { [weak self] in
            guard let self, self.installedDocumentSessionID == session,
                  self.localImages.reportedDenial == requiresAccess else { return }
            self.localImages.onFolderAccessNeeded?(session, requiresAccess)
        }
    }
}
