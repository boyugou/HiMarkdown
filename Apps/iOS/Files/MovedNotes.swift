import EditorKit
import os
import UIKit

/// Lets links in other notes follow what the person renames or moves in this window.
@MainActor
final class MovedNotes {
    enum Answer: Sendable { case update, always, leave }

    private static let all = NSHashTable<MovedNotes>.weakObjects()

    weak var window: WorkspaceSplitViewController?
    /// Tests give the answers themselves.
    lazy var ask: @MainActor (_ title: String, _ message: String) async -> Answer = { [weak self] in
        await self?.askInAlert(title: $0, message: $1) ?? .leave
    }

    init() { Self.all.add(self) }

    /// These have moved together, or are gone if they have no new place. Call this in the turn of
    /// the change. `folders` can have links to each other's notes only within one of them.
    func follow(_ changes: [(from: URL, to: URL?)], in folders: [URL]) {
        // A folder inside another one has nothing that the outer one does not have.
        for folder in folders where !folders.contains(where: { folder.path(inside: $0)?.isEmpty == false }) {
            let step = changes.map { old, new in
                MarkdownFolderMove(from: Self.path(old, in: folder), to: new.flatMap { Self.path($0, in: folder) })
            }.filter { $0.from != nil || $0.to != nil }
            guard !step.isEmpty else { continue }
            // Links that stay as they are lead to files that are gone, like those to deleted ones.
            // That matters only where others still wait.
            let policy = EditorPreferenceStore.movedLinks
            let steps = policy == .leave
                ? [step.map { .init(from: $0.from, to: nil) }, step.map { .init(from: nil, to: $0.to) }]
                : [step]
            FileMoves.shared.add(steps, in: folder) { [weak self] in await self?.updateLinks(in: folder) }
            // Another answer in Settings counts for what moves after it.
            if policy == .update { FileMoves.shared.agree(in: folder) }
        }
    }

    private func updateLinks(in folder: URL) async {
        let files = FileMoves.shared, moves = files.moves(in: folder)
        // The open notes can have links that are not saved yet.
        var unsaved: [[String]: [String]] = [:]
        for note in Self.all.allObjects.compactMap({ $0.window?.openNote }) {
            if let path = Self.path(note.file, in: folder) { unsaved[path, default: []].append(note.text) }
        }
        let found = await Task.detached(priority: .userInitiated) { [unsaved] in
            LinksToMovedNotes(moves, in: folder, unsaved: unsaved)
        }.value
        guard !Task.isCancelled else { return }
        guard !found.notes.isEmpty else {
            // A note that moves right now can have been at neither place during the search. Then its
            // move has cancelled this one, and the next search finds it.
            return await files.inTurn { if !Task.isCancelled { files.finish(in: folder) } }
        }
        let policy = files.isAgreed(in: folder) ? .update : EditorPreferenceStore.movedLinks
        if policy == .leave { return files.finish(in: folder) }
        if policy == .ask {
            let names = moves.newNames, count = found.notes.count
            let answer = await ask(
                names.count == 1
                    ? String(format: L("Update the links to “%@”?"), Self.displayName(names[0]))
                    : L("Update the links to the moved files?"),
                count == 1
                    ? L("1 document has links to update.")
                    : String(format: L("%d documents have links to update."), count)
            )
            // Something else has moved, and a new question comes for all of it.
            guard !Task.isCancelled else { return }
            if answer == .leave { return files.finish(in: folder) }
            if answer == .always { EditorPreferenceStore.movedLinks = .update }
            files.agree(in: folder)
        }
        let missed = await files.inTurn {
            guard !Task.isCancelled else { return [URL]() }
            // Never on the main thread: a note that is being opened waits for it.
            let missed = await Task.detached(priority: .userInitiated) { found.update() }.value
            files.finish(in: folder)
            return missed
        }
        report(missed)
    }

    /// Nothing is at the old place of a file any more, but its folder is there.
    private static func path(_ url: URL, in folder: URL) -> [String]? {
        url.deletingLastPathComponent().path(inside: folder).map { $0 + [url.lastPathComponent] }
    }

    private static func displayName(_ name: String) -> String {
        (name as NSString).pathExtension.lowercased() == "md" ? (name as NSString).deletingPathExtension : name
    }

    // MARK: - Alerts

    /// The question goes away when the task is cancelled.
    func askInAlert(title: String, message: String) async -> Answer {
        guard let presenter = await presenter() else { return .leave }
        let question = Question()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { show(question, title, message, on: presenter, for: $0) }
        } onCancel: {
            Task { await question.withdraw() }
        }
    }

    private func show(
        _ question: Question, _ title: String, _ message: String, on presenter: UIViewController,
        for continuation: CheckedContinuation<Answer, Never>
    ) {
        let reply = Reply(continuation)
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        func add(_ title: String, _ style: UIAlertAction.Style, _ result: Answer) -> UIAlertAction {
            let action = UIAlertAction(title: title, style: style) { _ in reply.give(result) }
            alert.addAction(action)
            return action
        }
        alert.preferredAction = add(L("Update Links"), .default, .update)
        _ = add(L("Always Update Links"), .default, .always)
        _ = add(L("Don’t Update"), .cancel, .leave)
        question.alert = alert
        presenter.present(alert, animated: true)
    }

    @MainActor
    private final class Question {
        /// The reply counts on the alert going away with the view that it stands on.
        weak var alert: UIAlertController?

        func withdraw() async {
            // The system ignores this while the alert is still coming in.
            while alert?.isBeingPresented == true { try? await Task.sleep(for: .milliseconds(50)) }
            alert?.dismiss(animated: true)
        }
    }

    /// An alert can also go away without an answer, with the view that it stands on.
    private final class Reply: Sendable {
        private let continuation: OSAllocatedUnfairLock<CheckedContinuation<Answer, Never>?>

        init(_ continuation: CheckedContinuation<Answer, Never>) {
            self.continuation = OSAllocatedUnfairLock(initialState: continuation)
        }

        deinit { give(.leave) }

        func give(_ answer: Answer) {
            let waiting = continuation.withLock { waiting in
                defer { waiting = nil }
                return waiting
            }
            waiting?.resume(returning: answer)
        }
    }

    /// Names notes whose links are not right, once nothing else is in front.
    func report(_ missed: [URL]) {
        guard !missed.isEmpty else { return }
        let names = missed.prefix(8).map(\.lastPathComponent) + (missed.count > 8 ? ["…"] : [])
        let alert = UIAlertController(
            title: L("Some links could not be updated."),
            message: String(
                format: L("Links in these documents may lead to the wrong place now: %@"),
                names.formatted(.list(type: .and, width: .narrow))
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L("OK"), style: .default))
        // What moves next does not take this back.
        Task { await presenter()?.present(alert, animated: true) }
    }

    /// What is in front. Another question comes first, and a sheet can be on its way out.
    /// Nil once the window is gone, or nobody needs an answer any more.
    private func presenter() async -> UIViewController? {
        while !Task.isCancelled, let window, window.viewIfLoaded?.window != nil {
            var front: UIViewController = window
            while let next = front.presentedViewController { front = next }
            if !front.isBeingDismissed, !front.isBeingPresented, !(front is UIAlertController) { return front }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }
}
