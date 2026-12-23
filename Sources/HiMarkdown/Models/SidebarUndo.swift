import Foundation
import PlatformKit

/// What was moved or renamed in the sidebar of one window, to be taken back. A change
/// can wait until a document has been written, so it counts once it has been made.
/// `UndoManager` would file such a change under the wrong command.
@MainActor
final class SidebarUndo {
    enum Command { case change, undo, redo }

    struct Change: Equatable {
        let from: URL
        let to: URL
        let isRename: Bool
        /// The documents as they were before it.
        var texts: MovedDocumentLinks.Texts = [:]

        var reversed: Change { Change(from: to, to: from, isRename: isRename, texts: texts) }
        var name: String { isRename ? L("Rename") : L("Move") }
    }

    private var done: [Change] = []
    private var undone: [Change] = []
    /// What an undo or redo has begun. The next one has to wait for it.
    private var pending: Change?
    private var isChanging = false

    var canUndo: Bool { pending == nil && done.last?.to.isMissingFile == false }
    var canRedo: Bool { pending == nil && undone.last?.from.isMissingFile == false }
    var undoTitle: String { UndoManager().undoMenuTitle(forUndoActionName: done.last?.name ?? "") }
    var redoTitle: String { UndoManager().redoMenuTitle(forUndoActionName: undone.last?.name ?? "") }

    /// The change that a command makes. Then `make` or `giveUp` has to follow.
    func take(_ command: Command) -> Change? {
        guard pending == nil else { return nil }
        switch command {
        case .change: return nil
        case .undo: pending = done.popLast()?.reversed
        case .redo: pending = undone.popLast()
        }
        return pending
    }

    /// Makes a change of this sidebar and remembers it.
    func make(
        _ change: Change, for command: Command, _ work: () throws -> MovedDocumentLinks.Texts
    ) rethrows {
        isChanging = true
        defer { isChanging = false }
        var made = change
        made.texts = try work()
        if command != .change { pending = nil }
        switch command {
        case .change:
            done.append(made)
            undone = []
        case .undo: undone.append(made.reversed)
        case .redo: done.append(made)
        }
    }

    /// An undo or redo was not possible. The earlier changes started from it, and
    /// what is at their places now can be something else.
    func giveUp(_ change: Change) {
        if change == pending { forgetAll() }
    }

    /// Another command or window has given this place to something else. The places of
    /// earlier changes around it are no longer those of the same files.
    func forgetChanges(at place: URL) {
        guard !isChanging else { return }
        func isConcerned(_ change: Change) -> Bool {
            [change.from, change.to].contains { $0.path(below: place) != nil || place.path(below: $0) != nil }
        }
        done.removeAll(where: isConcerned)
        undone.removeAll(where: isConcerned)
    }

    func forgetAll() {
        done = []
        undone = []
        pending = nil
    }
}
