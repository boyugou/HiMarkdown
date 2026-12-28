import Foundation

/// The set of Markdown documents currently open in a single window. The
/// workspace always holds at least one document (the editor never sits in a
/// document-less state) and tracks which one is active in the editor view.
/// Sidebar rows correspond one-to-one with `documents`; clicking a row sets
/// `activeIndex`.
///
/// The workspace is a value type so SwiftUI re-renders when any tab's text or
/// metadata changes. `activeDocument` is a passthrough to the active slot, so
/// edits flowing through the editor's `Binding<MarkdownDocument>` mutate the
/// element in place and preserve all per-tab state when the user switches away
/// and back.
struct MarkdownDocumentWorkspace: Equatable {
    private(set) var documents: [MarkdownDocument]
    private(set) var activeIndex: Int
    private(set) var recentlyClosedDocuments: [MarkdownDocument]

    init(initial: MarkdownDocument = .empty, recentlyClosed: [MarkdownDocument] = []) {
        self.documents = [initial]
        self.activeIndex = 0
        self.recentlyClosedDocuments = recentlyClosed
    }

    var activeDocument: MarkdownDocument {
        get { documents[activeIndex] }
        set { documents[activeIndex] = newValue }
    }

    var activeDocumentID: UUID {
        documents[activeIndex].sessionID
    }

    /// Switches the active tab to the document with the given session ID. A
    /// no-op when no such document is open.
    mutating func setActive(id: UUID) {
        if let index = documents.firstIndex(where: { $0.sessionID == id }) {
            activeIndex = index
        }
    }

    /// Replaces an open document while preserving its tab slot and active
    /// selection. Used by commands that update non-active tabs, such as Save
    /// All. Returns false when the target tab is no longer open.
    @discardableResult
    mutating func replaceDocument(sessionID: UUID, with document: MarkdownDocument) -> Bool {
        guard document.sessionID == sessionID,
              let index = documents.firstIndex(where: { $0.sessionID == sessionID }) else {
            return false
        }
        documents[index] = document
        return true
    }

    /// The outcome of applying a completed autosave to its tab.
    enum AutoSaveApplication: Equatable {
        /// The tab still matched the saved snapshot, so its full (now-clean)
        /// metadata replaced the live tab.
        case appliedSnapshot
        /// The tab had kept changing, so only the untitled autosave's destination
        /// `fileURL` was attached; the live text and dirty state are preserved.
        case claimedDestination
        /// The tab had kept changing, but it is the same file the snapshot was written
        /// to: only its saved baseline advanced to the written text, so the next
        /// autosave compares the disk against what this session last wrote. The live
        /// text and dirty state are preserved.
        case advancedBaseline
        /// Nothing was applied (tab closed, or a stale non-untitled snapshot).
        case rejected
    }

    /// Applies an autosaved document to the tab it belongs to (matched by
    /// sessionID), which need not be the active tab — the autosave is debounced
    /// per tab and can complete after the user has switched away. `accept` gates
    /// applying the full saved snapshot on whether the saved snapshot still
    /// matches that tab's live state (text unchanged, identity intact). Without
    /// routing by sessionID the saved metadata would land on (or be rejected by)
    /// the active tab instead.
    ///
    /// When the full snapshot is rejected because the user kept typing during
    /// the ~1s round trip, an untitled autosave still ATTACHES its destination
    /// `fileURL` to the live tab (keeping the tab's newer text and dirty state).
    /// This is the anti-orphan guarantee: the destination is session-stable, so
    /// the write already reused one file, and claiming the URL on the live tab
    /// lets the discard/Save-As cleanup find and remove that one backing file
    /// instead of leaving it stranded when the tab's `fileURL` stays nil.
    @discardableResult
    mutating func applyAutoSaved(
        _ savedDocument: MarkdownDocument,
        accept: (MarkdownDocument) -> Bool
    ) -> AutoSaveApplication {
        guard let index = documents.firstIndex(where: { $0.sessionID == savedDocument.sessionID }) else {
            return .rejected
        }

        if accept(documents[index]) {
            documents[index] = savedDocument
            return .appliedSnapshot
        }

        if claimUntitledAutosaveDestination(from: savedDocument, at: index) { return .claimedDestination }
        return advanceSavedBaseline(from: savedDocument, at: index) ? .advancedBaseline : .rejected
    }

    /// Records that the disk now holds `savedDocument`'s text for the live tab, which
    /// has typed on since. Without it the next autosave reads the disk, finds text
    /// the tab never recorded, and raises an external-change conflict that no one
    /// caused. Only for the same file: a snapshot written elsewhere says nothing
    /// about this tab's file.
    private mutating func advanceSavedBaseline(from savedDocument: MarkdownDocument, at index: Int) -> Bool {
        guard let savedURL = savedDocument.fileURL,
              documents[index].fileURL?.isSameDocument(as: savedURL) == true else {
            return false
        }
        documents[index].savedText = savedDocument.savedText
        documents[index].loadedFileModificationDate = savedDocument.loadedFileModificationDate
        documents[index].diskIdentity = savedDocument.diskIdentity
        documents[index].comparesExternalChangesByDate = savedDocument.comparesExternalChangesByDate
        documents[index].lineEnding = savedDocument.lineEnding
        return true
    }

    /// Attaches an untitled autosave's `fileURL` to the live tab WITHOUT touching
    /// its text (which the user has since changed). No-op unless `savedDocument`
    /// is an untitled autosave and the live tab has not yet claimed a file — so a
    /// tab already saved to a real file, or already pointing at this destination,
    /// is left untouched.
    private mutating func claimUntitledAutosaveDestination(
        from savedDocument: MarkdownDocument,
        at index: Int
    ) -> Bool {
        guard savedDocument.isAutosavedUntitled,
              let destinationURL = savedDocument.fileURL,
              documents[index].fileURL == nil else {
            return false
        }
        documents[index].fileURL = destinationURL
        documents[index].diskIdentity = savedDocument.diskIdentity
        documents[index].displayName = savedDocument.displayName
        documents[index].isAutosavedUntitled = true
        return true
    }

    /// The tab of a file, however its path is spelled: `/var` and `/private/var`
    /// from a bookmark, `a/../b` from a wikilink, a link or other capitals.
    private func tab(for url: URL) -> Int? {
        documents.firstIndex { $0.fileURL?.isSameDocument(as: url) == true }
    }

    /// Shows what is on the disk in a tab without unsaved text. The tab keeps
    /// the path it has.
    private mutating func refresh(_ index: Int, from loaded: MarkdownDocument) {
        guard !documents[index].isDirty else { return }
        var refreshed = documents[index].refreshed(fromDisk: loaded)
        refreshed.fileURL = documents[index].fileURL
        refreshed.displayName = documents[index].displayName
        documents[index] = refreshed
    }

    /// Appends a new tab and activates it.
    mutating func addNew(_ document: MarkdownDocument = .empty) {
        documents.append(document)
        activeIndex = documents.count - 1
    }

    /// An automatic recent file only replaces the untouched launch
    /// placeholder. Recovered work can still be added beside an active tab.
    @discardableResult
    mutating func applyStartupRestoration(
        _ result: StartupDocumentRestorationResult, canActivateRestoredDocument: Bool
    ) -> Bool {
        guard canActivateRestoredDocument || result.source == .recovery else { return false }
        let originalActive = activeDocumentID
        var addedDocument = false
        for document in result.documents {
            guard !documents.contains(where: { $0.sessionID == document.sessionID }) else { continue }
            if canActivateRestoredDocument {
                addOrActivate(document)
            } else {
                addNew(document)
            }
            addedDocument = true
        }
        if !canActivateRestoredDocument { setActive(id: originalActive) }
        return addedDocument
    }

    /// Adds the documents of a window that returned. They replace the untouched
    /// placeholder; what a person began in the meantime stays in front.
    mutating func addReopened(_ reopened: [MarkdownDocument], active: UUID?, replacingPlaceholder: Bool) {
        guard let first = reopened.first else { return }
        guard replacingPlaceholder, isLoneEmptyDefault else {
            documents += reopened
            return
        }
        documents = reopened
        setActive(id: first.sessionID)
        if let active { setActive(id: active) }
    }

    /// Apply a file read against the workspace that began it. A clean tab may
    /// have been saved, renamed, replaced or closed while waiting for the disk.
    @discardableResult
    mutating func applyDocumentOpen(
        _ document: MarkdownDocument, startedFrom initialWorkspace: Self, activate: Bool
    ) -> Bool {
        let existing = document.fileURL.flatMap(tab)
        let original = document.fileURL.flatMap(initialWorkspace.tab).map { initialWorkspace.documents[$0] }
        if let original, existing.map({ documents[$0].sessionID }) != original.sessionID { return false }
        if let existing {
            guard activate else { return false }
            if documents[existing] == original { refresh(existing, from: document) }
            activeIndex = existing
        } else if activate {
            if initialWorkspace.isLoneEmptyDefault, activeDocumentID == initialWorkspace.activeDocumentID,
               WelcomeViewVisibility.shouldShowWelcome(for: activeDocument), !activeDocument.isAutosavedUntitled {
                // A superseded batch may have appended a background tab while
                // this welcome placeholder was still waiting for its file.
                activeDocument = document
            } else {
                addOrActivate(document)
            }
        } else {
            documents.append(document)
        }
        return true
    }

    /// Adds the document or activates an existing tab when the same file is
    /// already open. The workspace's single empty default tab is reused
    /// (replaced) instead of accumulating a stale Untitled when the user
    /// opens their first file — so opening one file from the welcome state
    /// does not leave a phantom Untitled behind it.
    mutating func addOrActivate(_ document: MarkdownDocument) {
        if let existing = document.fileURL.flatMap(tab) {
            // Re-opening a file that is already open activates its tab. Only
            // replace the in-memory document when that tab has no unsaved edits,
            // so opening the same file again can never silently discard the
            // user's unsaved work; a clean tab is refreshed from the freshly
            // loaded copy (picking up any on-disk changes).
            refresh(existing, from: document)
            activeIndex = existing
            return
        }
        if isLoneEmptyDefault {
            documents[0] = document
            activeIndex = 0
            return
        }
        documents.append(document)
        activeIndex = documents.count - 1
    }

    /// The open and the recently closed documents in `place`, a file or a folder,
    /// with their paths below it.
    func paths(below place: URL) -> [UUID: String] {
        (documents + recentlyClosedDocuments).reduce(into: [:]) { paths, document in
            paths[document.sessionID] = document.fileURL?.path(below: place)
        }
    }

    /// Re-points those documents after the place was renamed or moved, so that
    /// they keep editing the same files.
    mutating func updateFileURLs(
        _ paths: [UUID: String], movedTo place: URL,
        _ followLinks: (inout MarkdownDocument, _ path: String) -> Void = { _, _ in }
    ) {
        update(paths) { document, path in
            let url = place.appendingPath(below: path)
            followLinks(&document, path)
            document.fileURL = url
            // The tab and window titles read displayName; without this the old
            // file name lingers until the next save.
            document.displayName = url.lastPathComponent
        }
    }

    /// Changes those documents where they are.
    mutating func update(_ paths: [UUID: String], _ change: (inout MarkdownDocument, _ path: String) -> Void) {
        func update(_ document: inout MarkdownDocument) {
            guard let path = paths[document.sessionID] else { return }
            change(&document, path)
        }
        for index in documents.indices { update(&documents[index]) }
        for index in recentlyClosedDocuments.indices { update(&recentlyClosedDocuments[index]) }
    }

    /// Whether a tab belongs to the file `url`, or to a file in the folder `url`.
    /// The file itself can be gone. The tab then has the only copy of the text,
    /// which another file with that name would replace. Tabs of `moving`, which
    /// is about to get the name, do not count.
    func hasOpenDocument(at url: URL, besides moving: [URL]) -> Bool {
        documents.contains { document in
            guard let file = document.fileURL,
                  file.path(below: url) != nil || file.isSameDocument(as: url) else { return false }
            return !moving.contains { file.path(below: $0) != nil }
        }
    }

    /// Removes the tab at the given index. The workspace always retains at
    /// least one document; closing the last tab inserts a fresh empty
    /// document so the editor is never document-less. `activeIndex` is
    /// adjusted to keep pointing at a sensible neighbor.
    mutating func close(at index: Int, recordForReopen: Bool = false) {
        guard documents.indices.contains(index) else { return }
        let removedDocument = documents[index]
        documents.remove(at: index)
        if recordForReopen {
            recentlyClosedDocuments.append(removedDocument)
        }
        if documents.isEmpty {
            documents = [.empty]
            activeIndex = 0
            return
        }
        if activeIndex >= documents.count {
            activeIndex = documents.count - 1
        } else if activeIndex > index {
            activeIndex -= 1
        }
    }

    /// Restores the most recently closed document tab, replacing the lone
    /// empty placeholder when appropriate. Returns false when nothing is
    /// available to reopen.
    @discardableResult
    mutating func reopenLastClosed() -> Bool {
        guard let document = recentlyClosedDocuments.popLast() else { return false }
        if let existing = document.fileURL.flatMap(tab) {
            activeIndex = existing
            return true
        }
        if isLoneEmptyDefault {
            documents[0] = document
            activeIndex = 0
            return true
        }
        documents.append(document)
        activeIndex = documents.count - 1
        return true
    }

    mutating func forgetLastClosed() {
        _ = recentlyClosedDocuments.popLast()
    }

    /// Whether the workspace currently holds only the welcome-state empty
    /// document (no file URL, no edits, not an autosaved untitled draft).
    /// Used to decide whether opening a file should replace that placeholder
    /// rather than accumulate next to it.
    var isLoneEmptyDefault: Bool {
        guard documents.count == 1 else { return false }
        let only = documents[0]
        return only.fileURL == nil
            && only.text.isEmpty
            && only.savedText.isEmpty
            && !only.isAutosavedUntitled
    }

    /// Whether "Revert to Saved" has a meaningful target for the active tab.
    /// A blank welcome-state document has nothing to restore; file-backed,
    /// edited, autosaved, or baseline-bearing documents can reload from disk
    /// or return to their saved text.
    var canRevertActiveDocument: Bool {
        activeDocument.fileURL != nil
            || activeDocument.isDirty
            || activeDocument.isAutosavedUntitled
            || !activeDocument.savedText.isEmpty
    }

    /// Whether any open tab has user-visible work that Save All should flush.
    /// Clean file-backed tabs do not need a no-op Save All menu command.
    var hasSaveableDocuments: Bool {
        documents.contains { $0.needsUserSaveDecision }
    }
}
