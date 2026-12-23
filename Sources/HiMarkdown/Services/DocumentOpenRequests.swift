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

    private struct Request {
        let operation: BlockOperation
        let complete: ([DocumentOpenResult], Bool) -> Void
        /// The files as they were asked for.
        let requested: [URL]
        /// Where they are now.
        let urls: [URL]
        var fileKeys: [URL] { requested.map(\.standardizedFileURL) }
    }

    private let load: @Sendable (URL) -> DocumentOpenResult
    private var pending: [UUID: Request] = [:]
    private var idleWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var newestRequestForFile: [URL: UUID] = [:]
    private var activationRequest: UUID?
    private(set) var hasRequestedDocuments = false
    var hasPendingRequests: Bool { !pending.isEmpty }

    convenience init() {
        self.init(load: Self.loadFile)
    }

    init(load: @escaping @Sendable (URL) -> DocumentOpenResult) {
        self.load = load
    }

    func open(_ urls: [URL], complete: @escaping ([DocumentOpenResult], Bool) -> Void) {
        guard !urls.isEmpty else { return }
        hasRequestedDocuments = true
        let id = UUID()
        activationRequest = id
        for url in urls { newestRequestForFile[url.standardizedFileURL] = id }
        read(id, requested: urls, at: urls, complete: complete)
    }

    private func read(
        _ id: UUID, requested: [URL], at urls: [URL], complete: @escaping ([DocumentOpenResult], Bool) -> Void
    ) {
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak self, weak operation, load] in
            var results: [DocumentOpenResult] = []
            for (url, requested) in zip(urls, requested) {
                guard operation?.isCancelled == false else { return }
                var result = load(url)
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
        pending[id] = Request(operation: operation, complete: complete, requested: requested, urls: urls)
        Self.ioQueue.addOperation(operation)
    }

    /// Reads that are under way in `place` begin again at its new place. Ask
    /// before the change.
    func follow(_ place: URL) -> @MainActor (_ new: URL) -> Void {
        let concerned = pending.mapValues { $0.urls.map { $0.path(below: place) } }
            .filter { _, paths in paths.contains { $0 != nil } }
        return { [self] new in
            for (id, paths) in concerned {
                guard let request = pending[id] else { continue }
                request.operation.cancel()
                let urls = zip(request.urls, paths).map { url, path in
                    path.map(new.appendingPath(below:)) ?? url
                }
                read(id, requested: request.requested, at: urls, complete: request.complete)
            }
        }
    }

    func preserveCurrentTab() {
        activationRequest = nil
    }

    func cancelPendingRequests() {
        for request in pending.values { request.operation.cancel() }
        pending.removeAll()
        newestRequestForFile.removeAll()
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

    private func finish(_ id: UUID, results: [DocumentOpenResult]) {
        guard let request = pending.removeValue(forKey: id) else { return }
        let mayActivate = activationRequest == id
        if mayActivate { activationRequest = nil }
        let current = zip(request.fileKeys, results).compactMap { key, result in
            newestRequestForFile[key] == id ? result : nil
        }
        // Keep the latest ticket while any older batch can still return the
        // same file, including after the newer tab has already closed.
        for key in request.fileKeys where !pending.values.contains(where: { $0.fileKeys.contains(key) }) {
            newestRequestForFile.removeValue(forKey: key)
        }
        request.complete(current, mayActivate)
        if pending.isEmpty { resumeIdleWaiters() }
    }

    private func resumeIdleWaiters() {
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters.values { waiter.resume() }
    }

    nonisolated private static func loadFile(_ url: URL) -> DocumentOpenResult {
        let loader = DocumentFileLoader()
        var recentLocation: DocumentOpenResult.RecentLocation?
        let controller = DocumentOpenController { url in
            try loader.load(url) { accessURL in
                recentLocation = .init(
                    accessURL: accessURL, normalizedPath: accessURL.resolvingSymlinksInPath().standardizedFileURL.path
                )
            }
        }
        var result = controller.open(url)
        result.requestedURL = url
        if result.document != nil {
            result.recentLocation = recentLocation
        }
        return result
    }
}
