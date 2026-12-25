import Foundation
import PlatformKit

/// What was moved, renamed or put in the Trash in the sidebar of one window, to be taken back. A change
/// can wait until a document has been written, so it counts once it has been made.
/// `UndoManager` would file such a change under the wrong command.
@MainActor
final class SidebarUndo {
    enum Command { case change, undo, redo }
    enum Kind { case move, rename, trash }

    struct Change: Equatable {
        struct File: Equatable {
            let move: FileMove
            /// The documents that have moved, as they were before it.
            var texts: MovedDocumentLinks.Texts = [:]
            /// Which file it is in the Trash. Once that is empty, another one can get its place there.
            var inTrash: FileIdentity?

            fileprivate var isInPlace: Bool {
                !move.to.isMissingItem && (inTrash == nil || inTrash == FileIdentity(at: move.to))
            }
        }

        var id = UUID()
        /// Files that were dragged together return together.
        var files: [File]
        let kind: Kind
        /// What became of the links that other documents have to them.
        var links = Links.unknown

        init(_ moves: [FileMove], kind: Kind) {
            files = moves.map { File(move: $0) }
            self.kind = kind
        }

        var moves: [FileMove] { files.map(\.move) }
        /// Whether all of them are where the change has put them.
        fileprivate var isInPlace: Bool { files.allSatisfy(\.isInPlace) }
        /// The Trash has been emptied, or somebody has taken it out. If the folder that it came from
        /// is not there either, both can be on a disk that returns.
        fileprivate var hasLeftTheTrash: Bool {
            kind == .trash && !isInPlace && !files.contains { file in
                [file.move.from, file.move.to].allSatisfy { $0.deletingLastPathComponent().isMissingItem }
            }
        }

        var reversed: Change {
            var change = self
            change.files = files.map {
                File(move: FileMove(from: $0.move.to, to: $0.move.from), texts: $0.texts, inTrash: $0.inTrash)
            }
            return change
        }

        var name: String {
            switch kind {
            case .move: L("Move")
            case .rename: L("Rename")
            case .trash: L("Move to Trash")
            }
        }
    }

    /// The way back does the same as the change, and asks nobody again.
    enum Links: Equatable {
        /// There were none, or nobody has decided about them yet.
        case unknown
        case left
        /// With the documents as they were before, if nothing else has changed them.
        case updated(MovedDocumentLinks.Texts)
    }

    private var done: [Change] = []
    private var undone: [Change] = []
    /// What an undo or redo has begun. The next one has to wait for it.
    private var pending: Change?
    private var isChanging = false
    /// What this sidebar has done last, as it was done.
    private var latest: Change?

    var canUndo: Bool { pending == nil && lastDone()?.isInPlace == true }
    var canRedo: Bool { pending == nil && undone.last?.reversed.isInPlace == true }
    var undoTitle: String { UndoManager().undoMenuTitle(forUndoActionName: lastDone()?.name ?? "") }
    var redoTitle: String { UndoManager().redoMenuTitle(forUndoActionName: undone.last?.name ?? "") }

    /// The change that a command takes back or makes again.
    func next(_ command: Command) -> UUID? {
        switch command {
        case .change: nil
        case .undo: lastDone()?.id
        case .redo: undone.last?.id
        }
    }

    /// What has left the Trash can never return, and must not stand in the way of earlier changes.
    private func lastDone() -> Change? {
        while let change = done.last, change.hasLeftTheTrash {
            done.removeLast()
            change.moves.forEach { forget($0.from) }
        }
        return done.last
    }

    /// The change that a command makes. Then `make` or `giveUp` has to follow.
    func take(_ command: Command) -> Change? {
        guard pending == nil else { return nil }
        switch command {
        case .change: return nil
        case .undo:
            _ = lastDone()
            pending = done.popLast()?.reversed
        case .redo: pending = undone.popLast()
        }
        return pending
    }

    /// Makes a change of this sidebar and remembers it, with what `work` adds to it.
    func make(_ change: Change, for command: Command, _ work: (inout Change) throws -> Void) rethrows {
        isChanging = true
        defer { isChanging = false }
        var made = command == .change ? change : pending ?? change
        try work(&made)
        latest = made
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
        if change.id == pending?.id { forgetAll() }
    }

    /// Something from the Trash could not go back, and nothing has changed. It never replaces
    /// anything, so somebody can make room for it and try again.
    func putOff(_ change: Change) {
        guard let pending, change.id == pending.id else { return }
        done.append(pending.reversed)
        self.pending = nil
    }

    /// The last change, for whoever asks first after it.
    func takeLatest() -> Change? {
        defer { latest = nil }
        return latest
    }

    func links(of change: UUID) -> Links? {
        ((pending.map { [$0] } ?? []) + done + undone).first { $0.id == change }?.links
    }

    func setLinks(_ links: Links, of changes: [UUID]) {
        func set(_ change: inout Change) { if changes.contains(change.id) { change.links = links } }
        for index in done.indices { set(&done[index]) }
        for index in undone.indices { set(&undone[index]) }
        if var change = pending {
            set(&change)
            pending = change
        }
    }

    /// Another command or window has given this place to something else. The places of
    /// earlier changes around it are no longer those of the same files.
    func forgetChanges(at place: URL) {
        if !isChanging { forget(place) }
    }

    private func forget(_ place: URL) {
        /// A change that is forgotten does not bring its files to where the next one looks for them.
        func forget(in changes: inout [Change], looksAt start: (FileMove) -> URL, brings end: (FileMove) -> URL) {
            var missing: [URL] = []
            for index in changes.indices.reversed() {
                let isForgotten = { (file: Change.File) in
                    [file.move.from, file.move.to].contains {
                        $0.path(below: place) != nil || place.path(below: $0) != nil
                    } || missing.contains { start(file.move).path(below: $0) != nil }
                }
                let forgotten = changes[index].files.filter(isForgotten)
                changes[index].files.removeAll(where: isForgotten)
                missing += forgotten.map { end($0.move) }
            }
            changes.removeAll(where: \.files.isEmpty)
        }
        forget(in: &done, looksAt: \.to, brings: \.from)
        forget(in: &undone, looksAt: \.from, brings: \.to)
    }

    func forgetAll() {
        done = []
        undone = []
        pending = nil
        latest = nil
    }
}
