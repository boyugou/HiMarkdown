import Foundation

@MainActor
final class RecoveryDraftScheduler {
    typealias Schedule = (@escaping @MainActor @Sendable () -> Void) -> Void

    private let schedule: Schedule
    private var isScheduled = false
    private var pendingDocuments: [UUID: MarkdownDocument] = [:]
    private var pendingOrder: [UUID] = []
    private var pendingPersistence: ((MarkdownDocument) -> Void)?

    init(schedule: @escaping Schedule) {
        self.schedule = schedule
    }

    convenience init(delay: TimeInterval = 0.5) {
        self.init { action in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
        }
    }

    func requestPersistence(
        _ document: MarkdownDocument,
        persist: @escaping (MarkdownDocument) -> Void
    ) {
        if pendingDocuments[document.sessionID] == nil {
            pendingOrder.append(document.sessionID)
        }
        pendingDocuments[document.sessionID] = document
        pendingPersistence = persist

        guard !isScheduled else {
            return
        }

        isScheduled = true
        schedule { [weak self] in
            self?.flushPendingPersistence()
        }
    }

    /// Drops any pending snapshot for `sessionID` so it can never be flushed.
    /// Called when a document is discarded or saved: its on-disk draft has just
    /// been cleared, and a debounced snapshot still queued from an edit inside the
    /// debounce window would otherwise re-write the draft on the next flush,
    /// resurrecting the discarded edits.
    func cancelPendingPersistence(for sessionID: UUID) {
        pendingDocuments[sessionID] = nil
        pendingOrder.removeAll { $0 == sessionID }
    }

    func flushPendingPersistence() {
        let documents = pendingOrder.compactMap { pendingDocuments[$0] }
        let persist = pendingPersistence
        pendingDocuments.removeAll()
        pendingOrder.removeAll()
        pendingPersistence = nil
        isScheduled = false

        guard let persist else {
            return
        }

        for document in documents {
            persist(document)
        }
    }
}
