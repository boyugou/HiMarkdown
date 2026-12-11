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
    var reportedDenial = false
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
        var needsFolder = false
        // A text-only render never scans attributes. If a window was updated
        // incrementally, keep notices for failed images in untouched windows.
        if localImages.encounteredDenial || localImages.reportedDenial,
           sourceTextStorage.length > 0 {
            sourceTextStorage.enumerateAttribute(
                .hiMarkdownImageNeedsFolderAccess,
                in: NSRange(location: 0, length: sourceTextStorage.length),
                options: .longestEffectiveRangeNotRequired
            ) { value, _, stop in
                if value != nil {
                    needsFolder = true
                    stop.pointee = true
                }
            }
        }
        guard localImages.reportedDenial != needsFolder || localImages.reportedSessionID != session else { return }
        localImages.reportedDenial = needsFolder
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
