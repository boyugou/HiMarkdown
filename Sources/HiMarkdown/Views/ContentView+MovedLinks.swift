import EditorKit
import SwiftUI

/// Links to what has moved in the open folder, in all of its documents.
extension ContentView {
    private var work: MovedLinksWork { documentWindow.movedLinks }

    /// The names on the way from the folder to these places as they are on the disk, nil for a
    /// place outside. A tab can know its file by other capitals. Ask before a file moves away.
    func places(of urls: [URL], in folder: WorkspaceFolder) -> [[String]?] {
        urls.map { url in
            guard let path = url.path(below: folder.url), !path.isEmpty else { return nil }
            var place = folder.url
            return path.components(separatedBy: "/").map { name in
                place = place.appendingPathComponent(name).spelledAsOnDisk
                return place.lastPathComponent
            }
        }
    }

    /// Tells the links that lead to a place which something has left, and have not followed yet.
    var movedBefore: MovedDocumentLinks.Check {
        guard let folder = workspaceFolder?.url.standardizedFileURL else { return { _, _ in false } }
        let options: String.CompareOptions = folder.isOnVolumeIgnoringCase ? .caseInsensitive : []
        return { [moves = work.moves, base = folder.pathComponents] target, document in
            let target = target.standardizedFileURL.pathComponents
            let document = document.standardizedFileURL.pathComponents
            guard target.starts(with: base) else { return false }
            return moves.leads(
                elsewhere: Array(target.dropFirst(base.count)),
                fromLinkIn: document.starts(with: base) ? Array(document.dropFirst(base.count)) : [],
                isSameName: { $0.compare($1, options: options) == .orderedSame }
            )
        }
    }

    /// Several files have moved together. `change` is the one of the sidebar that did it.
    func updateLinks(from old: [[String]?], to new: [URL], change: UUID? = nil) {
        guard let folder = workspaceFolder else { return }
        let step = zip(old, places(of: new, in: folder)).map { MarkdownFolderMove(from: $0, to: $1) }
            .filter { $0.from != nil || $0.to != nil }
        guard !step.isEmpty else { return }
        // The way back does what the person has decided about the change.
        let undo = documentWindow.folderUndo, links = change.flatMap(undo.links) ?? .unknown
        let policy = switch links {
        case .unknown: EditorPreferences.movedLinksPolicy()
        case .left: MovedLinksPolicy.leave
        case .updated: MovedLinksPolicy.update
        }
        if policy == .leave {
            if let change { undo.setLinks(.left, of: [change]) }
            return linksCannotFollow(to: old, in: folder, leavingFor: step.map(\.to))
        }
        if case .updated(let texts) = links, let change {
            // They are those before this step, and the next one brings others.
            undo.setLinks(.updated([:]), of: [change])
            work.add(step, change: change, isAgreed: true, returning: texts)
        } else {
            work.add(step, change: change, isAgreed: policy == .update)
        }
        followLinks(in: folder)
    }

    /// What was at these places is gone, or its links stay as they are. That matters only for
    /// links that have not followed yet.
    func linksCannotFollow(to old: [[String]?], in folder: WorkspaceFolder, leavingFor new: [[String]?] = []) {
        guard work.isUnderWay else { return }
        work.add(old.compactMap(\.self).map { MarkdownFolderMove(from: $0, to: nil) })
        work.add(new.compactMap(\.self).map { MarkdownFolderMove(from: nil, to: $0) })
        followLinks(in: folder)
    }

    private func followLinks(in folder: WorkspaceFolder) {
        guard work.moves.concernLinks else { return work.finish() }
        let generation = work.generation
        Task { if work.generation == generation { await updateLinks(in: folder) } }
    }

    private func updateLinks(in folder: WorkspaceFolder) async {
        let generation = work.generation, moves = work.moves, returning = work.returning
        let unsaved = documentWindows.unsavedTexts(in: folder.url)
        let syntaxOptions = EditorPreferences.currentMarkdownSyntax()
        let found = await Task.detached(priority: .userInitiated) {
            LinksToMovedFiles(
                moves, in: folder.url, unsaved: unsaved, returning: returning, syntaxOptions: syntaxOptions
            )
        }.value
        let isCurrent: @MainActor @Sendable () -> Bool = {
            work.generation == generation && workspaceFolder?.url == folder.url
        }
        guard isCurrent() else { return }
        guard !found.documents.isEmpty else { return work.finish() }

        guard !work.isAgreed else { return update(found, in: folder, if: isCurrent) }
        // From within a task, the question would hold up all others until somebody answers.
        // A drag and an open panel hold this up in turn.
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                // The question can be out of date before somebody sees it.
                guard isCurrent() else { return }
                let answer = prompts.updatesLinks(.init(
                    names: moves.newNames, documents: found.documents.count, folder: folder.url.lastPathComponent
                ))
                // The answer counts at once. What moves after it would have it asked for again.
                if answer.isForever {
                    let policy = answer.updates ? MovedLinksPolicy.update : .leave
                    UserDefaults.standard.set(policy.rawValue, forKey: EditorPreferences.movedLinksPolicyKey)
                }
                guard isCurrent() else { return }
                if answer.updates { return update(found, in: folder, if: isCurrent) }
                documentWindow.folderUndo.setLinks(.left, of: work.changes.compactMap(\.self))
                work.finish()
            }
        }
    }

    private func update(
        _ found: LinksToMovedFiles, in folder: WorkspaceFolder, if isCurrent: @escaping @MainActor () -> Bool
    ) {
        let undo = documentWindow.folderUndo, steps = work.changes, changes = steps.compactMap(\.self)
        documentWindows.update(
            found.updated, access: { workspaceFolderService.withFolderAccess(folder, $0) }, isNeeded: isCurrent
        ) { links in
            undo.setLinks(.updated(steps.count == 1 ? links.texts : [:]), of: changes)
            work.finish()
            guard !links.missed.isEmpty else { return }
            presentFileOperationFailure(
                .move, url: folder.url, error: MovedDocumentLinks.Missed(files: links.missed)
            )
        }
    }
}
