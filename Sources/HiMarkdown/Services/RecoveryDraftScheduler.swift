import Foundation

@MainActor
final class RecoveryDraftScheduler {
    typealias Schedule = (@escaping @MainActor @Sendable () -> Void) -> Void

    private let schedule: Schedule
    private var isScheduled = false
    private var pendingOrder: [UUID] = []
    private var pendingPersistence: ((UUID) -> Void)?

    init(schedule: @escaping Schedule) {
        self.schedule = schedule
    }

    convenience init(delay: TimeInterval = 0.5) {
        self.init { action in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
        }
    }

    func requestPersistence(
        for sessionID: UUID,
        persist: @escaping (UUID) -> Void
    ) {
        if !pendingOrder.contains(sessionID) {
            pendingOrder.append(sessionID)
        }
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
        pendingOrder.removeAll { $0 == sessionID }
    }

    func flushPendingPersistence() {
        let sessions = pendingOrder
        let persist = pendingPersistence
        pendingOrder.removeAll()
        pendingPersistence = nil
        isScheduled = false

        guard let persist else {
            return
        }

        for session in sessions {
            persist(session)
        }
    }
}
