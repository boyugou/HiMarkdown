import CoreServices
import Foundation

/// Watches a workspace folder for changes to its direct contents (files or
/// subdirectories added, removed, or renamed) and invokes `onChange` so the
/// browser can rebuild its tree.
///
/// Backed by a recursive FSEvents stream. Notifications are coalesced with a
/// short debounce so a burst of changes (e.g. an unzip or a bulk move) triggers
/// a single refresh.
final class WorkspaceFolderWatcher: @unchecked Sendable {
    // The stream and security scope belong to the connection queue.
    private var activeStream: ActiveStream?
    private let connectionQueue = DispatchQueue(label: "com.himarkdown.folder-watcher.connection", qos: .utility)
    private let queue = DispatchQueue(label: "com.himarkdown.folder-watcher")
    private let debounceInterval: DispatchTimeInterval
    private var pendingWorkItem: DispatchWorkItem?
    private let stateLock = NSLock()
    private var onChange: (@MainActor @Sendable () -> Void)?
    private var generation: UInt64 = 0

    /// - Parameter debounceInterval: how long to coalesce a burst of change
    ///   events before firing `onChange`. Defaults to 200ms.
    init(debounceInterval: DispatchTimeInterval = .milliseconds(200)) {
        self.debounceInterval = debounceInterval
    }

    /// Starts watching `url`, replacing any previous watch. `onChange` is
    /// invoked on the main queue after each (debounced) change.
    func start(url: URL, onChange: @escaping @MainActor @Sendable () -> Void) {
        let requestedGeneration = setOnChange(onChange)
        connectionQueue.async { [self] in
            guard currentGeneration() == requestedGeneration else { return }
            stopStream()
            startStream(url: url, generation: requestedGeneration)
        }
    }

    private func startStream(url: URL, generation: UInt64) {
        let startedScope = url.startAccessingSecurityScopedResource()
        var keepScope = false
        defer { if startedScope, !keepScope { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return }
        guard currentGeneration() == generation else { return }

        let callback = StreamCallback(watcher: self, generation: generation)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(callback).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<StreamCallback>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                if let pointer { Unmanaged<StreamCallback>.fromOpaque(pointer).release() }
            },
            copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents |
                kFSEventStreamCreateFlagNoDefer |
                kFSEventStreamCreateFlagUseCFTypes
        )
        guard let stream = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                let callback = Unmanaged<StreamCallback>.fromOpaque(info).takeUnretainedValue()
                callback.watcher?.scheduleChange(generation: callback.generation)
            },
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.1,
            flags
        ) else {
            return
        }
        withExtendedLifetime(callback) {}

        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }
        activeStream = ActiveStream(stream: stream, scopedURL: startedScope ? url : nil)
        keepScope = startedScope
    }

    /// Stops watching and releases the active event stream.
    func stop() {
        let stoppedGeneration = clearOnChange()
        connectionQueue.async { [self] in
            let stillStopped = stateLock.withLock { generation == stoppedGeneration }
            if stillStopped { stopStream() }
        }
    }

    private func stopStream() {
        activeStream?.stop()
        activeStream = nil
    }

    private func scheduleChange(generation scheduledGeneration: UInt64) {
        let work = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, let onChange = self.onChange(for: scheduledGeneration) else { return }
                onChange()
            }
        }
        guard replacePendingWorkItem(work, generation: scheduledGeneration) else { return }
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    private func replacePendingWorkItem(_ work: DispatchWorkItem, generation scheduledGeneration: UInt64) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard generation == scheduledGeneration else { return false }
        pendingWorkItem?.cancel()
        pendingWorkItem = work
        return true
    }

    private func setOnChange(_ callback: @escaping @MainActor @Sendable () -> Void) -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        generation &+= 1
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        onChange = callback
        return generation
    }

    @discardableResult
    private func clearOnChange() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        generation &+= 1
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        onChange = nil
        return generation
    }

    private func currentGeneration() -> UInt64? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return onChange == nil ? nil : generation
    }

    private func onChange(for scheduledGeneration: UInt64) -> (@MainActor @Sendable () -> Void)? {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard generation == scheduledGeneration else { return nil }
        return onChange
    }

    deinit {
        // Any queued connection operation retains self until it finishes.
        // Tear down off the delivery queue even if a callback released self.
        clearOnChange()
        if let activeStream {
            connectionQueue.async { activeStream.stop() }
        }
    }

    /// Owns a stream until its sole teardown on the connection queue.
    private struct ActiveStream: @unchecked Sendable {
        let stream: FSEventStreamRef
        let scopedURL: URL?

        func stop() {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            scopedURL?.stopAccessingSecurityScopedResource()
        }
    }

    private final class StreamCallback {
        weak var watcher: WorkspaceFolderWatcher?
        let generation: UInt64

        init(watcher: WorkspaceFolderWatcher, generation: UInt64) {
            self.watcher = watcher
            self.generation = generation
        }
    }
}
