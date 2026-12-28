import Foundation

/// Decides when a file may get another place, and which documents are not
/// written meanwhile.
///
/// Each window writes its own documents on its own queue, so that a slow disk
/// stops only the window that uses it. What must not overlap with a write comes
/// here instead: a file or folder is renamed, moved or put in the Trash, or a
/// document goes to another window. From the moment it is asked for, no window
/// begins a write of a document it concerns. It runs when the writes under way
/// are over, and the saves that waited then go to the new place. The work
/// belongs to the app: it is done even if the window that asked for it closes.
@MainActor
final class DocumentFileWork {
    typealias FollowUp = @MainActor () -> Void

    private struct Work {
        let id = UUID()
        /// The document that this sends to another window.
        let moves: UUID?
        let concerns: @MainActor (MarkdownDocument) -> Bool
        /// Returns what can wait until other windows save again, such as an alert.
        let perform: @MainActor () -> FollowUp?
    }

    private let windows: @MainActor () -> [DocumentWindow]
    private var waiting: [Work] = []
    private var isPerforming = false

    init(windows: @escaping @MainActor () -> [DocumentWindow]) {
        self.windows = windows
    }

    func perform(
        moving session: UUID? = nil,
        concerning concerns: @escaping @MainActor (MarkdownDocument) -> Bool,
        _ work: @escaping @MainActor () -> FollowUp?
    ) {
        waiting.append(Work(moves: session, concerns: concerns, perform: work))
        performReadyWork()
    }

    func holds(_ session: UUID) -> Bool {
        guard !waiting.isEmpty else { return false }
        return windows().lazy.flatMap(\.documents).contains { document in
            document.sessionID == session && waiting.contains { $0.concerns(document) }
        }
    }

    /// Called whenever a window has finished a write or a decision, or closed.
    func performReadyWork() {
        // A panel of the work itself lets other events in.
        guard !isPerforming else { return }
        while let work = nextReadyWork() {
            let schedulers = windows().compactMap { $0.actions?.autoSave }
            isPerforming = true
            schedulers.forEach { $0.suspend() }
            let followUp = work.perform()
            waiting.removeAll { $0.id == work.id }
            isPerforming = false
            schedulers.forEach { $0.resume() }
            followUp?()
        }
    }

    /// A window that closes has no write under way any more. Documents that are on
    /// their way to another window go there now instead of being closed with it.
    func sendDocuments(of window: DocumentWindow) {
        guard !isPerforming else { return }
        for work in waiting where work.moves.map(window.has) == true {
            waiting.removeAll { $0.id == work.id }
            work.perform()?()
        }
    }

    /// Work on the same documents keeps its order; other work does not wait.
    private func nextReadyWork() -> Work? {
        var concernedBefore: Set<UUID> = []
        for work in waiting {
            var isReady = true
            for window in windows() {
                let sessions = Set(window.documents.filter(work.concerns).map(\.sessionID))
                guard !sessions.isEmpty else { continue }
                if !sessions.isDisjoint(with: concernedBefore)
                    || window.actions?.autoSave.allowsFileWork(on: sessions) == false { isReady = false }
                concernedBefore.formUnion(sessions)
            }
            if isReady { return work }
        }
        return nil
    }
}
