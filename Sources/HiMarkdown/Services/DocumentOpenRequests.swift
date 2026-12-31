import Foundation

/// Owns the explicit file requests for one window. Reads from independent
/// requests can progress concurrently; files in a Finder selection finish in
/// order. Only the latest request can take keyboard focus.
@MainActor
final class DocumentOpenRequests {
    private static let ioQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.himarkdown.document-open"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    // A completed read must not queue behind four unrelated slow file reads.
    private static let pathQueue = DispatchQueue(label: "com.himarkdown.open-paths", qos: .userInitiated)

    /// A workspace row targets this exact path. Hold its folder grant for
    /// the actual read, even when a move has caused the request to restart.
    struct WorkspaceRead: Sendable {
        var folder: URL?
        var maxBytes: Int = .max
    }

    private struct Request {
        let workspace: WorkspaceRead?
        let operation: BlockOperation
        let complete: ([DocumentOpenResult], Bool) -> Void
        /// The files as they were asked for.
        let requested: [URL]
        /// Where they are now.
        let urls: [URL]
    }

    private let load: @Sendable (URL, WorkspaceRead?) -> DocumentOpenResult
    private var pending: [Int: Request] = [:]
    private var idleWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    /// Keep the intent of a newer open until every older read has finished.
    /// The newer tab may already have been closed by then.
    private var overlappingOpens: [Int: [URL]] = [:]
    private var pathRevision = 0
    private var lastIssued = 0
    private var activationRequest: Int?
    private(set) var hasRequestedDocuments = false
    var hasPendingRequests: Bool { !pending.isEmpty }

    convenience init() {
        self.init(load: Self.loadFile)
    }

    init(load: @escaping @Sendable (URL, WorkspaceRead?) -> DocumentOpenResult) {
        self.load = load
    }

    typealias Cancel = @MainActor () -> Void

    @discardableResult
    func open(
        _ urls: [URL], workspace: WorkspaceRead? = nil, complete: @escaping ([DocumentOpenResult], Bool) -> Void
    ) -> Cancel? {
        guard !urls.isEmpty else { return nil }
        hasRequestedDocuments = true
        lastIssued += 1
        let id = lastIssued
        activationRequest = id
        read(id, requested: urls, at: urls, workspace: workspace, complete: complete)
        // A move can have replaced the operation since the picker started the read.
        return { [weak self] in
            guard let self, let request = pending[id] else { return }
            request.operation.cancel()
            // The canceled request will never supply this file. An earlier
            // Finder selection must still be able to open its own copy.
            if overlappingOpens.removeValue(forKey: id) != nil { pathRevision += 1 }
            _ = retire(id)
            if pending.isEmpty { resumeIdleWaiters() }
        }
    }

    private func remember(_ urls: [URL], for id: Int) {
        guard !urls.isEmpty, pending.keys.contains(where: { $0 < id }) else { return }
        overlappingOpens[id, default: []] += urls
        pathRevision += 1
    }

    private func read(
        _ id: Int, requested: [URL], at urls: [URL], workspace: WorkspaceRead?,
        complete: @escaping ([DocumentOpenResult], Bool) -> Void
    ) {
        remember(urls, for: id)
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak self, weak operation, load] in
            var results: [DocumentOpenResult] = []
            for (url, requested) in zip(urls, requested) {
                guard operation?.isCancelled == false else { return }
                var result = load(url, workspace)
                result.requestedURL = requested
                results.append(result)
            }
            let completed = results
            DispatchQueue.main.async { [weak self, weak operation] in
                // It was finished already when its files got another place.
                guard operation?.isCancelled == false else { return }
                self?.finish(id, results: completed)
            }
        }
        pending[id] = Request(
            workspace: workspace,
            operation: operation,
            complete: complete,
            requested: requested,
            urls: urls
        )
        Self.ioQueue.addOperation(operation)
    }

    /// Reads that are under way in `place` begin again at its new place. Ask
    /// before the change.
    func follow(
        _ place: URL, resolvingFolder: @escaping @MainActor (URL) -> URL
    ) -> @MainActor (_ new: URL) -> Void {
        let concerned = pending.mapValues { request in
            (files: request.urls.map { $0.path(below: place) }, folder: request.workspace?.folder?.path(below: place))
        }.filter { _, paths in paths.files.contains { $0 != nil } }
        return { [self] new in
            for (id, paths) in concerned {
                guard let request = pending[id] else { continue }
                request.operation.cancel()
                let urls = zip(request.urls, paths.files).map { url, path in
                    path.map(new.appendingPath(below:)) ?? url
                }
                var workspace = request.workspace
                if let path = paths.folder {
                    workspace?.folder = resolvingFolder(new.appendingPath(below: path))
                }
                read(id, requested: request.requested, at: urls, workspace: workspace, complete: request.complete)
            }
        }
    }

    func preserveCurrentTab() {
        activationRequest = nil
    }

    func cancelPendingRequests() {
        for request in pending.values { request.operation.cancel() }
        pending.removeAll()
        overlappingOpens.removeAll()
        preserveCurrentTab()
        resumeIdleWaiters()
    }

    func waitUntilIdle() async {
        while hasPendingRequests, !Task.isCancelled {
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled { continuation.resume() }
                    else { idleWaiters[id] = continuation }
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.idleWaiters.removeValue(forKey: id)?.resume()
                }
            }
        }
    }

    private func finish(_ id: Int, results: [DocumentOpenResult], checkedRevision: Int? = nil) {
        guard let request = pending[id] else { return }
        if checkedRevision == nil, overlappingOpens[id] != nil {
            // A bookmark or coordinated read can lead to a different location.
            remember(results.flatMap(\.otherLocations), for: id)
        }
        if id < lastIssued, checkedRevision != pathRevision, !results.isEmpty,
           overlappingOpens.keys.contains(where: { $0 > id }) {
            // Two spellings of the same file must share a ticket. Resolving
            // links can touch a slow volume. Do it off the main thread, and
            // only when two requests have actually overlapped.
            let revision = pathRevision
            let newer = overlappingOpens.compactMap { $0.key > id ? $0.value : nil }
            Self.pathQueue.async { [weak self, weak operation = request.operation] in
                var paths = DocumentPathIndex<Void>()
                var seen: Set<URL> = []
                for batch in newer {
                    for url in batch where seen.insert(url).inserted {
                        guard operation?.isCancelled == false else { return }
                        paths.register((), at: url)
                    }
                }
                func superseded(_ url: URL) -> Bool { seen.contains(url) || paths.contains(url) }
                var current: [DocumentOpenResult] = []
                for result in results {
                    guard operation?.isCancelled == false else { return }
                    if let requested = result.requestedURL, superseded(requested) { continue }
                    if !result.otherLocations.contains(where: superseded) { current.append(result) }
                }
                let remaining = current
                DispatchQueue.main.async { [weak self, weak operation] in
                    guard operation?.isCancelled == false else { return }
                    self?.finish(id, results: remaining, checkedRevision: revision)
                }
            }
            return
        }

        let mayActivate = retire(id)
        request.complete(results, mayActivate)
        if pending.isEmpty { resumeIdleWaiters() }
    }

    private func retire(_ id: Int) -> Bool {
        pending.removeValue(forKey: id)
        if !overlappingOpens.isEmpty {
            let oldest = pending.keys.min() ?? lastIssued
            overlappingOpens = overlappingOpens.filter { $0.key > oldest }
        }
        let mayActivate = activationRequest == id
        if mayActivate { activationRequest = nil }
        return mayActivate
    }

    private func resumeIdleWaiters() {
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters.values { waiter.resume() }
    }

    nonisolated private static func loadFile(_ url: URL, workspace: WorkspaceRead?) -> DocumentOpenResult {
        let loader = DocumentFileLoader(maxBytes: workspace?.maxBytes ?? .max)
        var recentLocation: DocumentOpenResult.RecentLocation?
        let controller = DocumentOpenController { url in
            try loader.load(url, requiresRequestedPath: workspace != nil) { accessURL in
                recentLocation = .init(
                    accessURL: accessURL, normalizedPath: accessURL.resolvingSymlinksInPath().standardizedFileURL.path
                )
            }
        }
        var result = loader.fileAccess.withAccess(to: workspace?.folder.map { [$0] } ?? []) { controller.open(url) }
        result.requestedURL = url
        if result.document != nil {
            result.recentLocation = recentLocation
        }
        return result
    }
}

private extension DocumentOpenResult {
    /// Preserve the target identified while the security scope was active, even
    /// if a symlink changes or goes away before a slower batch completes.
    var otherLocations: [URL] {
        let resolved = recentLocation.map { URL(fileURLWithPath: $0.normalizedPath, isDirectory: false) }
        return [document?.fileURL, recentLocation?.accessURL, resolved].compactMap { $0 }.filter { $0 != requestedURL }
    }
}
