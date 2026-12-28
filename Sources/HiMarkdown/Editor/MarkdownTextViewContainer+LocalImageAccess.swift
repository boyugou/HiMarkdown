import AppKit
import MarkdownRender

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

struct LocalImageFileReader: Sendable {
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Hi Markdown Local Images"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    let startAccessing: @Sendable (URL) -> Bool
    let stopAccessing: @Sendable (URL) -> Void
    let read: @Sendable (URL, MarkdownImageCache.FileSignature?) -> MarkdownImageCache.FileRead

    init(
        startAccessing: @escaping @Sendable (URL) -> Bool = { $0.startAccessingSecurityScopedResource() },
        stopAccessing: @escaping @Sendable (URL) -> Void = { $0.stopAccessingSecurityScopedResource() },
        read: @escaping @Sendable (URL, MarkdownImageCache.FileSignature?) -> MarkdownImageCache.FileRead =
            MarkdownImageCache.readFile
    ) {
        self.startAccessing = startAccessing
        self.stopAccessing = stopAccessing
        self.read = read
    }

    func load(
        at url: URL,
        previousSignature: MarkdownImageCache.FileSignature?,
        workspaceFolder: URL?,
        bookmarks: SecurityScopedBookmarkStore,
        completion: @escaping @MainActor @Sendable (MarkdownImageCache.FileRead) -> Void
    ) -> BlockOperation {
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation] in
            guard let operation, !operation.isCancelled else { return }
            let access = SecurityScopedFileAccess(startAccessing: startAccessing, stopAccessing: stopAccessing)
            func readImage(inside folder: URL?) -> MarkdownImageCache.FileRead {
                if let folder {
                    return access.withAccess(to: folder) { read(url, previousSignature) }
                }
                return read(url, previousSignature)
            }

            var result = readImage(inside: workspaceFolder)
            // A restored workspace URL can lack a working scope even when
            // resolving a fresh grant returns the same path.
            if case .resolved(.permissionDenied, _) = result, !operation.isCancelled,
               let folder = bookmarks.enclosingFolderAccessURL(for: url) {
                result = readImage(inside: folder)
            }
            let loaded = result
            DispatchQueue.main.async {
                guard !operation.isCancelled else { return }
                completion(loaded)
            }
        }
        Self.queue.addOperation(operation)
        return operation
    }
}

struct LocalImageAccessState {
    struct Entry {
        let result: MarkdownLocalImageLoadResult
        let signature: MarkdownImageCache.FileSignature?
        var checkedAt: ContinuousClock.Instant
    }

    var workspace: WorkspaceImageAccess?
    var encounteredDenial = false
    var deniedImageLocation: Int?
    var deniedImageFolder: URL?
    var reportedSessionID: UUID?
    var onFolderAccessNeeded: ((UUID?, URL?) -> Void)?
    /// Asks the user for a folder, beginning with this one.
    var openFolder: ((URL) -> Void)?
    let reader: LocalImageFileReader
    var bookmarks = SecurityScopedBookmarkStore()
    var entries: [URL: Entry] = [:]
    var requests: [URL: BlockOperation] = [:]
    var usedURLs: Set<URL> = []
    var hasPendingPreviewUpdate = false
    var reportedDenial: Bool { deniedImageFolder != nil }

    init(reader: LocalImageFileReader = LocalImageFileReader()) {
        self.reader = reader
    }

    mutating func resetPreviews() {
        for request in requests.values { request.cancel() }
        requests.removeAll()
        entries.removeAll()
        hasPendingPreviewUpdate = false
    }

    mutating func revalidatePreviews() {
        for url in entries.keys { entries[url]?.checkedAt = .now - .seconds(1) }
    }

    mutating func forgetUnusedPreviews() {
        entries = entries.filter { usedURLs.contains($0.key) }
        let unusedRequests = requests.keys.filter { !usedURLs.contains($0) }
        for url in unusedRequests {
            requests.removeValue(forKey: url)?.cancel()
        }
    }
}

extension MarkdownTextViewContainer {
    var workspaceImageAccess: WorkspaceImageAccess? {
        get { localImages.workspace }
        set {
            guard localImages.workspace != newValue else { return }
            localImages.workspace = newValue
            localImages.resetPreviews()
            lastRenderedSnapshot = nil
            scheduleMarkdownRendering(preservingSelection: true)
        }
    }

    func configureLocalImageLoading() {
        renderer.localImageLoader = { [weak self] url, _ in
            self?.localImageResult(for: url) ?? .loading
        }
        renderer.missingPictureText = \.message
    }

    private func localImageResult(for resolvedURL: URL) -> MarkdownLocalImageLoadResult {
        let url = resolvedURL.standardizedFileURL
        let entry = localImages.entries[url]
        let now = ContinuousClock.now
        localImages.usedURLs.insert(url)
        // Check for external changes on demand, at most once a second per
        // reference. Keep drawing the current image while the check runs.
        if localImages.requests[url] == nil,
           entry.map({ $0.checkedAt.duration(to: now) >= .seconds(1) }) ?? true {
            let workspaceFolder = workspaceImageAccess.flatMap { $0.contains(url) ? $0.folderURL : nil }
            localImages.requests[url] = localImages.reader.load(
                at: url,
                previousSignature: entry?.signature,
                workspaceFolder: workspaceFolder,
                bookmarks: localImages.bookmarks
            ) { [weak self] read in
                self?.finishLocalImageRead(read, at: url)
            }
        }
        let result = entry?.result ?? .loading
        if case .permissionDenied = result { localImages.encounteredDenial = true }
        return result
    }

    private func finishLocalImageRead(_ read: MarkdownImageCache.FileRead, at url: URL) {
        localImages.requests.removeValue(forKey: url)
        let now = ContinuousClock.now
        switch read {
        case .unchanged:
            localImages.entries[url]?.checkedAt = now
        case .resolved(let result, let signature):
            let previous = localImages.entries.updateValue(
                .init(result: result, signature: signature, checkedAt: now), forKey: url
            )?.result ?? .loading
            // The page already gives this reason.
            switch (previous, result) {
            case (.notFound, .notFound), (.notAPicture, .notAPicture), (.permissionDenied, .permissionDenied):
                return
            default:
                guard !sourceCodeMode else { return }
                localImages.hasPendingPreviewUpdate = true
                scheduleMarkdownRendering(preservingSelection: true)
            }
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
