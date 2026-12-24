import Foundation
import MarkdownCore
import os

/// A document or folder that has got another name or place in a folder. Paths have the names on
/// the way from the folder.
public struct MarkdownFolderMove: Equatable, Sendable {
    /// Nil for a place outside the folder.
    public let from: [String]?
    public let to: [String]?

    public init(from: [String]?, to: [String]?) { (self.from, self.to) = (from, to) }
}

/// What has moved in a folder, in one step or in several. For the links to it, all of them count
/// together, as if everything had gone from its first place to its last one at once.
public struct MarkdownFolderMoves: Equatable, Sendable {
    private struct Move: Equatable {
        /// Nil for what comes from outside the folder.
        let from: [String]?
        let to: [String]
        var isElsewhere: Bool { from != nil && from != to }
    }

    private var steps: [[MarkdownFolderMove]] = []
    /// A file can have left a folder that moved, too, so the longest path decides.
    private var all: [Move] = []

    /// Several files that move together are one step.
    public init(_ step: [MarkdownFolderMove] = []) { if !step.isEmpty { add(step) } }

    /// Whether links inside the folder can lead to another place now.
    public var concernLinks: Bool { all.contains(where: \.isElsewhere) }

    /// The names now of what links can have led to before.
    public var newNames: [String] { all.filter(\.isElsewhere).compactMap(\.to.last) }

    /// Every link to one of the old places has one of these names in it.
    var formerNames: [String] { all.filter(\.isElsewhere).compactMap(\.from?.last) }

    /// Adds what has moved after all of these.
    public mutating func add(_ step: [MarkdownFolderMove]) {
        steps.append(step)
        for (old, new) in step.map({ ($0.from, $0.to) }) {
            let origin = old.flatMap(formerPlace(of:))
            all = all.compactMap { move in
                if let old, move.to.starts(with: old) {
                    return new.map { Move(from: move.from, to: $0 + move.to.dropFirst(old.count)) }
                }
                // Somebody has deleted what was at the new place.
                if let new, move.to.starts(with: new) { return nil }
                return move
            }
            if let new, !all.contains(where: { $0.to == new }) { all.append(Move(from: origin, to: new)) }
        }
    }

    /// Nil for what was not in the folder, and for something new at a place that another
    /// file or folder has left.
    public func formerPlace(of path: [String]) -> [String]? {
        let move = all.filter { path.starts(with: $0.to) }.max { $0.to.count < $1.to.count }
        let former = move.map { move in move.from.map { $0 + path.dropFirst(move.to.count) } } ?? path
        return former.flatMap { place(of: $0) == path ? $0 : nil }
    }

    func place(of former: [String], isSameName: (String, String) -> Bool = { $0 == $1 }) -> [String] {
        let moves = all.compactMap { move in move.from.map { (from: $0, to: move.to) } }
            .filter { former.starts(with: $0.from, by: isSameName) }
        guard let move = moves.max(by: { $0.from.count < $1.from.count }) else { return former }
        return move.to + former.dropFirst(move.from.count)
    }

    /// Whether a link to `place` in the document that is at `path` now means a file elsewhere.
    public func leads(
        elsewhere place: [String], fromLinkIn path: [String], isSameName: (String, String) -> Bool = { $0 == $1 }
    ) -> Bool {
        target(place, ofLinkIn: path, isSameName: isSameName) != place
    }

    /// Where the target of a relative link in the document at `path` is now. When a document moves,
    /// it gets new links to all that moves in the same step, and to nothing else.
    func target(
        _ written: [String], ofLinkIn path: [String], isSameName: (String, String) -> Bool
    ) -> [String] {
        var target = written, path = path
        for step in steps.reversed() {
            guard let own = step.first(where: { $0.to.map(path.starts(with:)) == true }), let place = own.to
            else { continue }
            // The new places come first, because an old one can differ from them only in its capitals.
            if let move = step.first(where: { $0.to.map { target.starts(with: $0, by: isSameName) } == true }) {
                guard let old = move.from, let new = move.to else { return written }
                target = old + target.dropFirst(new.count)
            } else if step.contains(where: { $0.from.map { target.starts(with: $0, by: isSameName) } == true }) {
                // Somebody has written the link after the move.
                return written
            }
            guard let old = own.from else { break }
            path = old + path.dropFirst(place.count)
        }
        let place = place(of: target, isSameName: isSameName)
        return place == target ? written : place
    }
}

extension MarkdownFolderMoves: ExpressibleByArrayLiteral {
    public init(arrayLiteral step: MarkdownFolderMove...) { self.init(step) }
}

/// The links of a folder's documents that have to change after a move, so that they lead
/// to the same files as before.
///
/// A document that moves gets its own relative links with the move, also when it leaves the
/// folder. Here they count only as far as something else has moved before or after it.
public struct MarkdownMovedLinks: Sendable {
    private let folder: URL
    private let moves: MarkdownFolderMoves
    private let wikilinks: MarkdownWikilinkMoves
    private let ignoresCase: Bool
    private let syntaxOptions: MarkdownSyntaxOptions
    /// What every relative link to one of the old places contains. Nil if that cannot be said.
    private let marks: [String]?

    /// `documents` are the documents of the folder after the moves. `ignoresCase` says
    /// whether the disk does.
    public init(
        _ moves: MarkdownFolderMoves, in folder: URL, documents: [[String]], ignoresCase: Bool,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) {
        self.folder = folder.standardizedFileURL
        self.moves = moves
        self.ignoresCase = ignoresCase
        self.syntaxOptions = syntaxOptions
        wikilinks = MarkdownWikilinkMoves(moves, documents: documents)
        // Letters and digits are written as they are, unless with a percent sign.
        let marks = moves.formerNames.map { name in
            let runs: [Substring] = name.split { !$0.isLetter && !$0.isNumber }
            return runs.max { $0.count < $1.count }.map { String($0) } ?? ""
        }
        self.marks = marks.contains("") ? nil : marks
    }

    /// The new text of the document that is at `path` after the moves, or nil if it stays the same.
    public func text(_ text: String, ofDocumentAt path: [String]) -> String? {
        let named = wikilinks.text(text, ofDocumentAt: path, syntaxOptions: syntaxOptions)
        guard mayLinkToMovedFile(text) else { return named }
        let file = path.reduce(folder) { $0.appendingPathComponent($1, isDirectory: false) }
        let old = named ?? text
        let new = MarkdownRelativeReferenceRebaser.rebase(
            old, from: file, to: file, syntaxOptions: syntaxOptions, relocatedTarget: { place(of: $0, linkedIn: path) }
        )
        return new.utf8.elementsEqual(old.utf8) ? named : new
    }

    /// The documents whose text changes. This reads all of them, so do not call it on the
    /// main thread. `read` returns the text of the file and, if somebody edits it, the one that
    /// is not saved yet.
    public func changedDocuments(
        among documents: [[String]], reading read: @Sendable ([String]) -> [String]
    ) -> [[String]] {
        let found = OSAllocatedUnfairLock(initialState: [Int]())
        DispatchQueue.concurrentPerform(iterations: documents.count) { index in
            autoreleasepool {
                let path = documents[index]
                guard read(path).contains(where: { text($0, ofDocumentAt: path) != nil }) else { return }
                found.withLock { $0.append(index) }
            }
        }
        return found.withLock { $0 }.sorted().map { documents[$0] }
    }

    private func mayLinkToMovedFile(_ text: String) -> Bool {
        guard let marks, !text.contains("%") else { return true }
        return marks.contains { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    private func place(of target: URL, linkedIn path: [String]) -> URL? {
        let names = target.standardizedFileURL.pathComponents, base = folder.pathComponents
        guard names.starts(with: base, by: isSameName) else { return nil }
        let former = Array(names.dropFirst(base.count))
        let place = moves.target(former, ofLinkIn: path, isSameName: isSameName)
        return place == former ? nil : place.reduce(folder) { $0.appendingPathComponent($1, isDirectory: false) }
    }

    private func isSameName(_ name: String, _ other: String) -> Bool {
        name.compare(other, options: ignoresCase ? .caseInsensitive : []) == .orderedSame
    }
}
