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
    private var stream: FSEventStreamRef?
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
        stop()
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return }
        setOnChange(onChange)

        let watcherPointer = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(
            version: 0,
            info: watcherPointer,
            retain: nil,
            release: nil,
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
                let watcher = Unmanaged<WorkspaceFolderWatcher>.fromOpaque(info).takeUnretainedValue()
                watcher.scheduleChange()
            },
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.1,
            flags
        ) else {
            clearOnChange()
            return
        }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    /// Stops watching and releases the active event stream.
    func stop() {
        clearOnChange()
        replacePendingWorkItem(nil)
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
    }

    private func scheduleChange() {
        guard let scheduledGeneration = currentGeneration() else { return }
        let work = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, let onChange = self.onChange(for: scheduledGeneration) else { return }
                onChange()
            }
        }
        replacePendingWorkItem(work)
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    /// Cancels the outstanding debounce work item and stores `work` in its place,
    /// under `stateLock`. `pendingWorkItem` is touched both from the FSEvents
    /// `queue` (scheduleChange) and from the main actor / deinit (stop), so the
    /// swap must be synchronized like the other shared state.
    private func replacePendingWorkItem(_ work: DispatchWorkItem?) {
        stateLock.lock()
        pendingWorkItem?.cancel()
        pendingWorkItem = work
        stateLock.unlock()
    }

    private func setOnChange(_ callback: @escaping @MainActor @Sendable () -> Void) {
        stateLock.lock()
        generation &+= 1
        onChange = callback
        stateLock.unlock()
    }

    private func clearOnChange() {
        stateLock.lock()
        generation &+= 1
        onChange = nil
        stateLock.unlock()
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
        stop()
    }
}
