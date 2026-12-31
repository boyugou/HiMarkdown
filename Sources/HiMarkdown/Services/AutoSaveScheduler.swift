import CoreFoundation
import Foundation

@MainActor
final class AutoSaveScheduler {
    typealias Schedule = (@escaping @MainActor @Sendable () -> Void) -> Void
    /// The disk write. Runs OFF the main actor on `AutoSaveIO`'s serial queue, so
    /// it must not touch main-actor state; it returns the saved document (or
    /// `nil`) plus any alert to surface.
    typealias Write = @Sendable (MarkdownDocument) -> DocumentAutoSaveResult
    /// The main-actor follow-up run after a write completes: surface the write's
    /// alert and apply the saved document to its tab. Never crosses to the write
    /// queue (see `inFlightApplies`), so it may freely capture main-actor state.
    typealias ApplyResult = @MainActor (_ original: MarkdownDocument, _ result: DocumentAutoSaveResult) -> Void

    private let schedule: Schedule
    private let io: AutoSaveIO
    private var isScheduled = false
    /// Keep the latest request per tab, in request order. The session ID is
    /// stable across file moves and the first save of an untitled document.
    private typealias PendingSave = (document: MarkdownDocument, write: Write, apply: ApplyResult)
    private var pendingSaves: [PendingSave] = []
    /// Follow-ups for debounced writes that are still running off the main actor.
    /// The apply closure stays here on the main actor (never captured into the
    /// `@Sendable` write closure), so it can hold non-`Sendable` main-actor state
    /// (the SwiftUI view) while the write runs on the serial queue.
    private struct Flight {
        let document: MarkdownDocument
        let apply: ApplyResult
        let receipt: AutoSaveReceipt
    }

    private var inFlightApplies: [Int: Flight] = [:]
    private var nextInFlightID = 0
    private var suspensions = 0

    /// Whether the file of this document is about to change its place. It is
    /// not written meanwhile; see `DocumentFileWork`.
    var isHeld: @MainActor (UUID) -> Bool = { _ in false }
    /// Tells that a write or a decision is over, for work that waits for it.
    var didSettle: @MainActor () -> Void = {}

    private var close: CloseRequest?
    private var documentActions: [DocumentAction] = []

    private struct DocumentAction {
        let sessions: Set<UUID>
        let perform: @MainActor () -> Void
    }

    private struct CloseRequest {
        let id: UUID
        let scope: DocumentCloseScope
        var waiting: Bool
        var afterWrites: (@MainActor @Sendable () -> Void)?
    }

    func canPrepareClose(_ scope: DocumentCloseScope) -> Bool {
        if let close { return close.waiting && scope.priority > close.scope.priority }
        return suspensions == 0
    }

    func prepareClose(_ scope: DocumentCloseScope) -> DocumentClosePreparation? {
        guard canPrepareClose(scope) else { return nil }
        if close == nil { suspend() }
        let id = UUID()
        let hasWrites = hasDispatchedWrites(for: scope)
        close = CloseRequest(id: id, scope: scope, waiting: hasWrites)
        return DocumentClosePreparation(scheduler: self, id: id, hasWrites: hasWrites)
    }

    fileprivate func afterCloseWrites(id: UUID, action: @escaping @MainActor @Sendable () -> Void) {
        guard let current = close, current.id == id else { return }
        if hasDispatchedWrites(for: current.scope) {
            close?.afterWrites = action
        } else {
            io.deliverOnMain(action)
        }
    }

    private func hasDispatchedWrites(for scope: DocumentCloseScope) -> Bool {
        if case .tab(let sessionID) = scope { return isWriting(sessionID: sessionID) }
        return !inFlightApplies.isEmpty
    }

    fileprivate func beginCloseDecision(id: UUID) -> Bool {
        guard close?.id == id else { return false }
        close?.waiting = false
        return true
    }

    fileprivate func releaseClose(id: UUID, abandoningDocumentActions: Bool) {
        guard close?.id == id else { return }
        if abandoningDocumentActions { documentActions.removeAll() }
        close = nil
        resume()
    }

    func isWriting(sessionID: UUID) -> Bool {
        inFlightApplies.values.contains { $0.document.sessionID == sessionID }
    }

    /// Whether the files of these documents can change their place now.
    func allowsFileWork(on sessions: Set<UUID>) -> Bool {
        suspensions == 0 && !sessions.contains { isWriting(sessionID: $0) }
    }

    /// A manual file command reads the saved baseline after any matching
    /// write's result has reached the workspace. Hold new writes for its tabs
    /// while it waits, then hold all writes while it owns the native panel.
    func afterAutosaves(for sessions: Set<UUID>, perform: @escaping @MainActor () -> Void) {
        guard close == nil else { return }
        documentActions.append(DocumentAction(sessions: sessions, perform: perform))
        runReadyDocumentAction()
    }

    private func runReadyDocumentAction() {
        guard suspensions == 0, let action = documentActions.first,
              !action.sessions.contains(where: { isWriting(sessionID: $0) || isHeld($0) })
        else { return }
        documentActions.removeFirst()
        suspend()
        defer { resume() }
        action.perform()
    }

    private func scheduleWaitingWork() {
        guard suspensions == 0 else { return }
        // Autosave results also arrive during AppKit's modal run loop. Let
        // the current panel (or tab close) finish before starting a new command.
        let loop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(loop, RunLoop.Mode.default.rawValue as CFString) { [weak self] in
            MainActor.assumeIsolated {
                self?.didSettle()
                self?.runReadyDocumentAction()
            }
        }
        CFRunLoopWakeUp(loop)
    }

    init(schedule: @escaping Schedule, io: AutoSaveIO) {
        self.schedule = schedule
        self.io = io
    }

    /// Test seam: an injectable debounce timer with synchronous inline IO, so a
    /// requested autosave runs (write + apply) as soon as the scheduled action
    /// fires, without hopping threads.
    convenience init(schedule: @escaping Schedule) {
        self.init(schedule: schedule, io: .synchronous())
    }

    /// Production: a real debounce timer plus a serial background IO queue, so
    /// the debounced write runs off the main actor.
    convenience init(delay: TimeInterval = 1.0) {
        self.init(
            schedule: { action in
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
            },
            io: .serial()
        )
    }

    func requestAutoSave(
        _ document: MarkdownDocument,
        allowsUntitledDocuments: Bool = false,
        write: @escaping Write,
        applyResult: @escaping ApplyResult
    ) {
        cancelPendingAutoSave(for: document)
        // Undo can return to the old saved text just before a previous
        // write lands. Keep that request until its real baseline is known.
        guard document.fileURL != nil || allowsUntitledDocuments,
              document.isDirty || isWriting(sessionID: document.sessionID) else { return }
        pendingSaves.append((document, write, applyResult))
        schedulePendingSaves()
    }

    /// Backgrounding waits for the bytes on disk. Apply earlier results
    /// before dispatching another snapshot of the same tab, even if AppKit
    /// has not delivered their main-thread callbacks yet.
    func flushPendingAutoSave() {
        guard suspensions == 0 else { return }
        if !documentActions.isEmpty || pendingSaves.contains(where: { isHeld($0.document.sessionID) }) {
            // A manual command is already waiting. Keep unrelated tabs
            // moving without blocking the window on that command's write.
            performPendingSaves()
            return
        }
        guard !pendingSaves.isEmpty || !inFlightApplies.isEmpty else { return }
        isScheduled = false
        suspend()
        defer { resume() }
        drainDispatchedWrites()
        dispatchReadySaves()
        drainDispatchedWrites()
    }

    private func drainDispatchedWrites() {
        guard !inFlightApplies.isEmpty else { return }
        let ids = inFlightApplies.keys.sorted()
        io.barrier()
        for id in ids { completeInFlightWrite(id: id) }
    }

    private func performPendingSaves() {
        isScheduled = false
        // Held while a prompt is open; `resume()` reschedules the kept writes.
        guard suspensions == 0 else { return }
        dispatchReadySaves()
    }

    private func dispatchReadySaves() {
        let pending = pendingSaves.filter { !holds($0) }
        pendingSaves.removeAll { !holds($0) }

        for entry in pending {
            enqueueWrite(document: entry.document, write: entry.write, apply: entry.apply)
        }
    }

    private func enqueueWrite(
        document: MarkdownDocument,
        write: @escaping Write,
        apply: @escaping ApplyResult
    ) {
        let id = nextInFlightID
        nextInFlightID += 1
        let receipt = AutoSaveReceipt()
        inFlightApplies[id] = Flight(document: document, apply: apply, receipt: receipt)

        let deliverOnMain = io.deliverOnMain
        io.enqueue { [weak self] in
            receipt.record(write(document))
            deliverOnMain {
                self?.completeInFlightWrite(id: id)
            }
        }
    }

    private func completeInFlightWrite(id: Int) {
        // The synchronous flush and the queued callback share this one claim.
        guard let flight = inFlightApplies.removeValue(forKey: id) else { return }
        let result = flight.receipt.result
        updateWaitingSave(after: flight.document, result: result)
        flight.apply(flight.document, result)
        // Signal only after the tab has received the saved baseline and
        // any newly created URL. A tab close waits for its own writes.
        if let current = close, let afterWrites = current.afterWrites,
           !hasDispatchedWrites(for: current.scope) {
            close?.afterWrites = nil
            io.deliverOnMain(afterWrites)
        }
        scheduleWaitingWork()
        schedulePendingSaves()
    }

    /// A newer snapshot can predate this write's delivery. Compare that
    /// edit against the bytes we just wrote so a third-party write between
    /// saves still triggers the normal conflict check.
    private func updateWaitingSave(after original: MarkdownDocument, result: DocumentAutoSaveResult) {
        guard let index = pendingSaves.firstIndex(where: { $0.document.sessionID == original.sessionID })
        else { return }
        let next = pendingSaves[index].document
        if let saved = result.document,
           next.fileURL == original.fileURL, next.loadedFileModificationDate == original.loadedFileModificationDate,
           next.savedText.isLiterallyEqual(to: original.savedText) {
            pendingSaves[index].document.advanceSavedBaseline(from: saved)
        }
        if !pendingSaves[index].document.isDirty { pendingSaves.remove(at: index) }
    }

    /// Drops the pending slot for `document`. A document the user discarded must
    /// never be written by a debounced autosave that was already queued.
    func cancelPendingAutoSave(for document: MarkdownDocument) {
        pendingSaves.removeAll { $0.document.sessionID == document.sessionID }
    }

    /// Holds debounced writes while a modal decision (the unsaved-changes prompt)
    /// is open: a write that lands then would save the very edits the user may be
    /// about to discard. Calls nest; pending writes are kept and rescheduled by the
    /// matching `resume()`.
    func suspend() {
        suspensions += 1
    }

    func resume() {
        suspensions = max(0, suspensions - 1)
        guard suspensions == 0 else { return }
        scheduleWaitingWork()
        schedulePendingSaves()
    }

    private func schedulePendingSaves() {
        guard suspensions == 0, !isScheduled,
              pendingSaves.contains(where: { !holds($0) }) else { return }
        isScheduled = true
        schedule { [weak self] in
            self?.performPendingSaves()
        }
    }

    private func holds(_ save: PendingSave) -> Bool {
        let session = save.document.sessionID
        return isWriting(sessionID: session) || isHeld(session) || documentActions
            .contains { $0.sessions.contains(session) }
    }
}

enum DocumentCloseScope {
    case tab(UUID)
    case window
    case application

    var priority: Int {
        switch self {
        case .tab: 0
        case .window: 1
        case .application: 2
        }
    }
}

@MainActor
struct DocumentClosePreparation {
    fileprivate let scheduler: AutoSaveScheduler
    fileprivate let id: UUID
    let hasWrites: Bool

    func afterWrites(_ action: @escaping @MainActor @Sendable () -> Void) {
        scheduler.afterCloseWrites(id: id, action: action)
    }

    func beginDecision() -> Bool {
        scheduler.beginCloseDecision(id: id)
    }

    func release(abandoningDocumentActions: Bool = false) {
        scheduler.releaseClose(id: id, abandoningDocumentActions: abandoningDocumentActions)
    }
}
