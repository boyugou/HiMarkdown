import EditorKit
import Foundation
import os

/// The renames and moves of all windows, one after another, and what has moved until the links
/// to it have followed. The notes with these links are found by their places, so nothing else
/// moves while they are written. A question to the person holds nothing up.
@MainActor
final class FileMoves {
    static let shared = FileMoves()

    // MARK: - One after another

    private var isBusy = false
    private var next: [CheckedContinuation<Void, Never>] = []

    /// Waits until nothing else moves. Do not call this again within `work`.
    func inTurn<Value>(_ work: @MainActor () async -> Value) async -> Value {
        if isBusy { await withCheckedContinuation { next.append($0) } }
        isBusy = true
        let value = await work()
        if next.isEmpty { isBusy = false } else { next.removeFirst().resume() }
        return value
    }

    // MARK: - Until the links follow

    private struct Waiting {
        var moves = MarkdownFolderMoves()
        /// The person has agreed to an earlier move of these, and is not asked again.
        var isAgreed = false
        var work: Task<Void, Never>?
    }

    private var waiting: [URL: Waiting] = [:] {
        didSet {
            let moves = waiting.mapValues(\.moves)
            Self.waitingMoves.withLock { $0 = moves }
        }
    }

    /// The same for work away from the main thread, which nothing changes during a turn.
    private nonisolated static let waitingMoves = OSAllocatedUnfairLock(initialState: [URL: MarkdownFolderMoves]())

    /// Whether the file that a link in this note means has moved, and the link still waits for that.
    /// Nothing is at its place then, but the link is not one that leads nowhere.
    nonisolated static func isElsewhere(_ target: URL, linkedIn note: URL) -> Bool {
        let target = target.standardizedFileURL.pathComponents, note = note.standardizedFileURL.pathComponents
        return waitingMoves.withLock { $0 }.contains { folder, moves in
            let base = folder.standardizedFileURL.pathComponents
            guard target.starts(with: base), note.starts(with: base) else { return false }
            let values = try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            let options: String.CompareOptions = values?.volumeSupportsCaseSensitiveNames == false
                ? .caseInsensitive
                : []
            return moves.leads(
                elsewhere: Array(target.dropFirst(base.count)), fromLinkIn: Array(note.dropFirst(base.count)),
                isSameName: { $0.compare($1, options: options) == .orderedSame }
            )
        }
    }

    func moves(in folder: URL) -> MarkdownFolderMoves { waiting[folder]?.moves ?? .init() }

    func isAgreed(in folder: URL) -> Bool { waiting[folder]?.isAgreed == true }

    func agree(in folder: URL) { waiting[folder]?.isAgreed = true }

    /// Adds what has moved, in the turn of the change. `updateLinks` starts again with all moves
    /// that are waiting, and what has begun for the earlier ones is cancelled.
    func add(
        _ steps: [[MarkdownFolderMove]], in folder: URL, updateLinks: @escaping @MainActor () async -> Void
    ) {
        var all = waiting[folder] ?? Waiting()
        for step in steps { all.moves.add(step) }
        all.work?.cancel()
        all.work = all.moves.concernLinks ? Task { await updateLinks() } : nil
        waiting[folder] = all.work == nil ? nil : all
    }

    func finish(in folder: URL) { waiting[folder] = nil }
}
