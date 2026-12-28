import EditorKit
import Foundation
import MarkdownCore

/// The documents of a folder that link to something that has moved in it.
struct LinksToMovedFiles: Sendable {
    /// Their paths from the folder.
    let documents: [String]
    private let folder: URL
    private let links: MarkdownMovedLinks
    private let returning: MovedDocumentLinks.Texts

    /// Reads all documents of the folder, so do not call it on the main thread. `unsaved` has
    /// texts that only a window has. `returning` has those of the change that this one takes back.
    init(
        _ moves: MarkdownFolderMoves, in folder: URL, unsaved: [String: [String]] = [:],
        returning: MovedDocumentLinks.Texts = [:], syntaxOptions: MarkdownSyntaxOptions
    ) {
        let hasAccess = folder.startAccessingSecurityScopedResource()
        defer { if hasAccess { folder.stopAccessingSecurityScopedResource() } }
        let paths = WorkspaceFolderTree.documentPaths(WorkspaceFolderTree.build(at: folder, sort: .nameAscending))
        let ignoresCase = folder.isOnVolumeIgnoringCase
        @Sendable func key(_ path: [String]) -> String {
            MovedDocumentLinks.key(path.joined(separator: "/"), ignoresCase: ignoresCase)
        }
        let links = MarkdownMovedLinks(
            moves, in: folder, documents: paths, ignoresCase: ignoresCase, syntaxOptions: syntaxOptions
        )
        let found = links.changedDocuments(among: paths) { path in
            let file = MovedDocumentLinks.text(of: folder.appendingPath(below: path.joined(separator: "/")))
            return (file.map { [$0] } ?? []) + unsaved[key(path), default: []]
        }
        // The texts are filed under the places that the documents had until now.
        var returned: [[String]: ReplacedText] = [:]
        if !returning.isEmpty {
            for path in paths { returned[path] = moves.formerPlace(of: path).flatMap { returning[key($0)] } }
        }
        let known = returned.keys.filter { !found.contains($0) }
        documents = (found + known).map { $0.joined(separator: "/") }
        (self.folder, self.links) = (folder, links)
        self.returning = Dictionary(returned.map { (key($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Reads each of the documents again when it changes their links.
    var updated: MovedDocumentLinks {
        MovedDocumentLinks(in: folder, documents: documents, returning: returning) { [links] text, path in
            links.text(text, ofDocumentAt: path.components(separatedBy: "/"))
        }
    }
}

/// What has moved in the folder of a window, until the links of its documents follow.
@MainActor
final class MovedLinksWork {
    private(set) var moves = MarkdownFolderMoves()
    /// The changes of the sidebar that did it, with a nil for everything else.
    private(set) var changes: [UUID?] = []
    /// Whether somebody has agreed to it, so that nobody is asked again.
    private(set) var isAgreed = false
    /// The documents before the one change that this takes back.
    private(set) var returning: MovedDocumentLinks.Texts = [:]
    /// Changes when something else has moved, so that what has begun for this is out of date.
    private(set) var generation = 0
    private(set) var isUnderWay = false
    private var waiting: [@MainActor () -> Void] = []

    /// Whether something else than this change is waiting for its links.
    func isUnderWay(besides change: UUID) -> Bool { isUnderWay && changes != [change] }

    func add(
        _ step: [MarkdownFolderMove], change: UUID? = nil, isAgreed: Bool = false,
        returning: MovedDocumentLinks.Texts = [:]
    ) {
        guard !step.isEmpty else { return }
        // The texts between several steps are not known.
        self.returning = isUnderWay ? [:] : returning
        if !changes.contains(change) { changes.append(change) }
        moves.add(step)
        self.isAgreed = self.isAgreed || isAgreed
        isUnderWay = true
        generation += 1
    }

    func whenFinished(_ work: @escaping @MainActor () -> Void) { waiting.append(work) }

    /// The window has closed.
    func end() {
        waiting = []
        finish()
    }

    func finish() {
        (moves, changes, isAgreed, returning) = (.init(), [], false, [:])
        generation += 1
        isUnderWay = false
        let ready = waiting
        waiting = []
        guard !ready.isEmpty else { return }
        // What has called this may have something left to do.
        DispatchQueue.main.async { ready.forEach { $0() } }
    }
}
