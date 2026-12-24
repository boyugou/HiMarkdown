import PlatformKit
import SwiftUI
import UIKit

/// The app's root on iPad/iPhone: a two-column split of the My Files browser
/// (primary) and the open document's editor (secondary). On a regular width
/// (landscape iPad, large iPad portrait) the browser and editor sit side by
/// side, like the Mac editor's sidebar + document. On a compact width (iPhone,
/// or a narrow iPad multitasking slot) it collapses to a single navigation
/// stack: the browser, pushing the editor when a document opens. The browser
/// routes every open request here through `openDocument`, so create / tap /
/// import / Handoff all land in the same column.
final class WorkspaceSplitViewController: UISplitViewController, UISplitViewControllerDelegate,
    UINavigationControllerDelegate {
    private let browser: MyFilesViewController
    private let locations: OutsideLocations
    private var currentEditor: EditorViewController?
    private let makeDocument: (URL) -> MarkdownUIDocument

    private struct OpenRequest: Equatable {
        var url: URL
        var target: DocumentReveal?
        var newNote: NewNote?
    }

    /// The document most recently requested to open. A document's `close` is async,
    /// so a rapid switch (tap B while A is still closing) records B here and
    /// presents it once A's close completes — the editor and the persisted
    /// last-opened/selection never disagree.
    private var pendingOpen: OpenRequest?
    private var openings = 0
    /// Between one column and two, the system takes the editor off the screen to
    /// put it elsewhere. Nobody has gone back then, and the document stays open.
    private var isChangingColumns = false {
        didSet { if isChangingColumns { currentEditor?.holdEditing() } else { currentEditor?.resumeHeldEditing() } }
    }

    /// A flush-and-close → present transition is in flight.
    private var isTransitioningDocument = false
    private typealias CloseAction = (Bool, @escaping () -> Void) -> Void
    private var actionsAfterClose: [CloseAction] = []
    private var activeFileChanges = 0
    private var hasDeferredDocumentTransition = false

    let movedNotes = MovedNotes()

    /// The person has renamed, moved or deleted these in this window, all in one step.
    private func linksFollow(_ changes: [(from: URL, to: URL?)]) {
        movedNotes.follow(changes, in: [MyFilesStore.documentsRoot] + locations.folders.map(\.url))
    }

    /// The text on the screen, which may not be saved yet.
    var openNote: (file: URL, text: String)? {
        currentEditor.flatMap { $0.isDocumentReady ? ($0.documentFileURL, $0.document.source) : nil }
    }

    /// The root browser, for open-in / Handoff routing from the scene.
    var rootBrowser: MyFilesViewController { browser }

    /// The document currently open in the editor, for per-scene state
    /// restoration so two windows resume their own documents (not a shared one).
    var currentOpenDocumentURL: URL? { currentEditor?.documentFileURL }

    /// The live editor holding `url`, or `nil` when it is not the document
    /// open in THIS window. A mutation that targets an open document (e.g.
    /// `AppendToMarkdownDocumentIntent`) must route through this editor's
    /// in-memory source rather than writing to disk directly underneath it.
    func openEditor(for url: URL) -> EditorViewController? {
        isDocumentOpen(url) ? currentEditor : nil
    }

    init(
        locations: OutsideLocations = .shared,
        makeDocument: @escaping (URL) -> MarkdownUIDocument = MarkdownUIDocument.init(fileURL:)
    ) {
        self.locations = locations
        self.makeDocument = makeDocument
        browser = MyFilesViewController(locations: locations)
        super.init(style: .doubleColumn)
        delegate = self
        movedNotes.window = self
        browser.owner = self
        // Sidebar beside the document on a regular width; the browser can be
        // hidden to give the editor the full width.
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile

        let primaryNav = UINavigationController(rootViewController: browser)
        primaryNav.navigationBar.prefersLargeTitles = true
        // Observe the compact navigation stack so a back-swipe that pops the
        // editor resets the coordinator (see navigationController(_:didShow:)).
        primaryNav.delegate = self
        setViewController(primaryNav, for: .primary)
        setViewController(makePlaceholderNav(), for: .secondary)
        applyThemeAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Pins the whole window (sidebar + editor) to the selected theme's
    /// appearance, so a forced light/dark theme doesn't leave the sidebar
    /// following the device while the editor adopts the theme — the two would
    /// otherwise read as a jarring light/dark split. The adaptive System theme
    /// resolves to `.unspecified`, so the window keeps following the device.
    func applyThemeAppearance() {
        overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
    }

    /// Settings belong to the app, so they open from the list and from the editor.
    /// Changes show at once in the open document.
    func presentSettings() {
        let settings = MarkdownSettingsView(
            onApply: { [weak self] in
                guard let self else { return }
                currentEditor?.applyReaderSettings()
                applyThemeAppearance()
                presentedViewController?.overrideUserInterfaceStyle = overrideUserInterfaceStyle
            },
            onDone: { [weak self] in self?.dismiss(animated: true) }
        )
        let host = UIHostingController(rootView: settings)
        host.modalPresentationStyle = .formSheet
        // A presented sheet takes its appearance from the window, not the presenter's
        // override, so it is pinned to the theme too.
        host.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }

    private var didRestoreAtLaunch = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didRestoreAtLaunch else { return }
        didRestoreAtLaunch = true
        guard !Self.requestsVerificationLaunch else { return }
        // On a regular width (iPad), resume the last document beside the sidebar
        // so the detail is never empty — a freshly created split with an empty
        // detail resolves to an overlay (sidebar floating over the detail), while
        // a real editor in the detail tiles cleanly. Skip when a document already
        // opened from an incoming open-in / Handoff URL, or on a compact width
        // (iPhone) where launching into the browser list is correct.
        guard traitCollection.horizontalSizeClass == .regular, currentEditor == nil, openings == 0 else { return }
        if !restoreLastDocument() {
            // Empty store: tile the placeholder beside the sidebar once the
            // initial appearance settles (no document to resume).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.currentEditor == nil, !self.isCollapsed else { return }
                self.setViewController(self.makePlaceholderNav(), for: .secondary)
                self.show(.secondary)
            }
        }
    }

    /// Opens the last-opened document (or, failing that, the most recently
    /// modified document in the root) so an iPad launch lands tiled in a
    /// document. Returns false when there is nothing to open.
    @discardableResult
    private func restoreLastDocument() -> Bool {
        if let last = EditorPreferenceStore.lastOpenedDocument, openDocument(named: last) { return true }
        return openMostRecentOwnDocument()
    }

    private func openMostRecentOwnDocument() -> Bool {
        let recent = MyFilesStore().items(in: MyFilesStore.documentsRoot, sort: .modified, ascending: false)
        if let document = recent.first(where: { !$0.isDirectory }) {
            openDocument(document.url)
            return true
        }
        return false
    }

    /// Opens the document that a `DocumentReference` names. An outside document can
    /// take a moment to find; another one opened in the meantime wins. Returns false
    /// when there is nothing to open.
    @discardableResult
    func openDocument(named reference: String) -> Bool {
        if let own = DocumentReference.ownDocument(reference) {
            openDocument(own)
            return true
        }
        guard DocumentReference.mayBeOutside(reference, in: locations) else { return false }
        let request = beginOpening()
        Task {
            let url = await DocumentReference.outsideDocument(reference, in: locations)
            guard isLatestOpening(request), currentEditor == nil, pendingOpen == nil else { return }
            if let url { openDocument(url) } else if !isCollapsed { _ = openMostRecentOwnDocument() }
        }
        return true
    }

    /// Finding an outside document can take a while. What the person opens later wins.
    @discardableResult
    func beginOpening() -> Int {
        openings += 1
        return openings
    }

    func isLatestOpening(_ opening: Int?) -> Bool { opening == openings }

    /// Opens `url` in the secondary (editor) column, flushing and closing any
    /// document already open there first. On a compact width this pushes the
    /// editor onto the browser's stack; on a regular width it fills the detail
    /// column beside the browser.
    func openDocument(_ url: URL, revealing target: DocumentReveal? = nil, newNote: NewNote? = nil) {
        beginOpening()
        browser.selectedURL = url
        if !isTransitioningDocument, isDocumentOpen(url), currentEditor?.canKeepOpen == true {
            show(.secondary)
            currentEditor?.reveal(target)
            return
        }
        goNext(to: OpenRequest(url: url, target: target, newNote: newNote))
        transitionDocument()
    }

    /// A note that was made for a destination that is never shown goes away.
    private func goNext(to request: OpenRequest?) {
        if let dropped = pendingOpen, let note = dropped.newNote, dropped.url != request?.url {
            Task.detached { MyFilesStore().discardIfWithoutText(note, at: dropped.url) }
        }
        pendingOpen = request
    }

    /// Keep the outgoing editor discoverable until its last write finishes.
    /// Only the latest destination is installed. A tap on Back or a disconnect
    /// received while saving clears that destination.
    private func transitionDocument() {
        guard !isTransitioningDocument else { return }
        guard activeFileChanges == 0 else {
            hasDeferredDocumentTransition = true
            return
        }
        guard let editor = currentEditor else { presentDestination(); return }
        // An unread file has no editable buffer. Let its UIDocument finish in
        // the background when the user navigates away. A file move or deletion
        // still waits for the presenter to relinquish the URL.
        if editor.isAwaitingFirstRead, actionsAfterClose.isEmpty {
            currentEditor = nil
            editor.flushAndCloseDocument()
            presentDestination()
            return
        }
        isTransitioningDocument = true
        editor.flushAndCloseDocument(keepsName: !actionsAfterClose.isEmpty) { success in
            let actions = self.actionsAfterClose
            self.actionsAfterClose.removeAll()
            guard success else {
                self.goNext(to: nil)
                self.browser.selectedURL = editor.documentFileURL
                self.isTransitioningDocument = false
                self.show(.secondary)
                for action in actions { action(false, {}) }
                return
            }
            self.currentEditor = nil
            self.finishTransition(after: actions[...])
        }
    }

    private func finishTransition(after actions: ArraySlice<CloseAction>) {
        if let action = actions.first {
            action(true) { self.finishTransition(after: actions.dropFirst()) }
            return
        }
        isTransitioningDocument = false
        if activeFileChanges != 0 {
            hasDeferredDocumentTransition = true
            return
        }
        presentDestination()
        // On a wide iPad the browser stays visible across saves and never
        // receives viewWillAppear. Refresh the search in its current folder.
        let folder = browser.navigationController?.viewControllers.last { $0 is MyFilesViewController }
        (folder as? MyFilesViewController)?.refreshSearchIfNeeded()
    }

    private func presentDestination() {
        guard let request = pendingOpen else {
            browser.selectedURL = nil
            setViewController(makePlaceholderNav(), for: .secondary)
            if isCollapsed { show(.primary) }
            return
        }
        pendingOpen = nil
        let url = request.url
        browser.selectedURL = url
        let editor = EditorViewController(document: makeDocument(url))
        let reference = DocumentReference.string(for: url, in: locations)
        editor.onDocumentOpened = { [weak self, weak editor] in
            guard let self, let editor, self.currentEditor === editor else { return }
            EditorPreferenceStore.lastOpenedDocument = reference
        }
        editor.onOpeningFailed = {
            guard EditorPreferenceStore.lastOpenedDocument == reference else { return }
            EditorPreferenceStore.lastOpenedDocument = nil
        }
        editor.document.onMove = { [weak self, weak editor] old, new in
            guard let self, let editor else { return }
            let isLastOpened = EditorPreferenceStore.lastOpenedDocument == DocumentReference.string(
                for: old,
                in: locations
            )
            locations.fileDidMove(from: old, to: new)
            if isLastOpened {
                EditorPreferenceStore.lastOpenedDocument = DocumentReference.string(for: new, in: locations)
            }
            if pendingOpen?.url.isSameFile(as: old) == true { pendingOpen?.url = new }
            editor.updateLocation()
            if currentEditor === editor, !isTransitioningDocument { browser.selectedURL = new }
        }
        editor.locations = locations
        editor.newNote = request.newNote
        editor.document.onDeletion = { [weak self, weak editor] file, trash in
            guard let self, let editor, currentEditor === editor else { return }
            let name = editor.navigationItem.title ?? ""
            if let location = locations.file(at: file) { locations.remove(location) }
            closeCurrentDocument()
            presentDeletion(of: name, isInTrash: trash != nil)
        }
        editor.onClose = { [weak self, weak editor] in
            guard let self, let editor, self.currentEditor === editor else { return }
            self.closeCurrentDocument()
        }
        editor.onRename = { [weak self] in self?.linksFollow([($0, $1)]) }
        editor.isMovingWithinWindow = { [weak self] in self?.isChangingColumns ?? false }
        editor.reveal(request.target)
        currentEditor = editor
        setViewController(UINavigationController(rootViewController: editor), for: .secondary)
        showEditor()
    }

    /// A tap can arrive while the list is still sliding back in. The system ignores
    /// `show` until that is over, which is one step after it calls the completion.
    private func showEditor() {
        guard isCollapsed, let sliding = browser.navigationController?.transitionCoordinator else {
            show(.secondary)
            return
        }
        sliding.animate(alongsideTransition: nil) { _ in
            DispatchQueue.main.async { [weak self] in
                if let self, currentEditor != nil { show(.secondary) }
            }
        }
    }

    private func presentDeletion(of name: String, isInTrash: Bool) {
        let alert = UIAlertController(
            title: String(
                format: NSLocalizedString("\u{201C}%@\u{201D} was deleted", comment: "A document, by another app"), name
            ),
            message: isInTrash
                ? NSLocalizedString("It is under Recently Deleted in the Files app.", comment: "")
                : NSLocalizedString("Another app or another device deleted this document.", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        (presentedViewController ?? self).present(alert, animated: true)
    }

    func closeCurrentDocument() {
        // A linked note that is still looked for does not open over the list.
        beginOpening()
        goNext(to: nil)
        transitionDocument()
    }

    /// Receives a document handed off from another device: writes the streamed
    /// content into the local store (uniquifying the name so it can't clobber an
    /// unrelated file) and opens it. The content travels rather than the path,
    /// so a file local to the other device opens here regardless of where it
    /// lived.
    func receiveHandoff(_ payload: MarkdownHandoffPayload) {
        let base = MarkdownFileNameSanitizer.component((payload.fileName as NSString).deletingPathExtension)
        do {
            let target = try browser.store.createFile(
                Data(payload.contents.utf8),
                named: base.isEmpty ? NSLocalizedString("Handoff", comment: "") : base,
                extension: "md", in: MyFilesStore.documentsRoot
            )
            browser.reload(animated: true)
            openDocument(target)
        } catch {
            // Nothing to open; stay where we are.
        }
    }

    /// Whether `url` is the document currently open in the editor.
    func isDocumentOpen(_ url: URL) -> Bool {
        currentEditor?.documentFileURL.standardizedFileURL == url.standardizedFileURL
    }

    /// Waits for the last save before touching the open file or a containing folder. A
    /// document that is still being read follows the change. One close gate covers a
    /// whole batch, and requests that arrive meanwhile follow their item to its final
    /// location. `preparation` can take a while and holds up no other change.
    func changeFiles(
        _ items: [MyFilesItem], onCloseFailure: @escaping () -> Void = {},
        after preparation: @escaping @MainActor () async -> Void = {},
        perform change: @escaping (@escaping ([(item: MyFilesItem, destination: URL?)]) -> Void) -> Void
    ) {
        let apply: CloseAction = { canProceed, finish in
            guard canProceed else { onCloseFailure(); finish(); return }
            self.activeFileChanges += 1
            let changed: ([(item: MyFilesItem, destination: URL?)]) -> Void = { changed in
                self.linksFollow(changed.filter { $0.item.url != $0.destination }.map { ($0.item.url, $0.destination) })
                if let pending = self.pendingOpen {
                    for (item, newURL) in changed {
                        guard let relative = item.relativePath(to: pending.url) else { continue }
                        self.pendingOpen = newURL.map { root in
                            var pending = pending
                            pending.url = relative.reduce(root) { $0.appendingPathComponent($1) }
                            return pending
                        }
                        break
                    }
                }
                self.activeFileChanges -= 1
                let resume = self.activeFileChanges == 0 && self.hasDeferredDocumentTransition
                if resume { self.hasDeferredDocumentTransition = false }
                finish()
                if resume { self.transitionDocument() }
            }
            Task {
                await preparation()
                await FileMoves.shared.inTurn {
                    await withCheckedContinuation { done in
                        change { changed($0); done.resume() }
                    }
                }
            }
        }
        guard let open = currentOpenDocumentURL, items.contains(where: { $0.relativePath(to: open) != nil }) else {
            apply(true, {})
            return
        }
        if !isTransitioningDocument { pendingOpen = OpenRequest(url: open, target: nil) }
        actionsAfterClose.append(apply)
        transitionDocument()
    }

    private func makePlaceholderNav() -> UINavigationController {
        // Keep the (empty) navigation bar visible: a secondary nav controller
        // with a hidden bar makes the split resolve to an overlay instead of
        // tiling the sidebar beside it.
        UINavigationController(rootViewController: EditorPlaceholderViewController())
    }

    override func willTransition(
        to newCollection: UITraitCollection, with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        if newCollection.horizontalSizeClass != traitCollection.horizontalSizeClass {
            isChangingColumns = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                self?.isChangingColumns = false
            }
        }
        super.willTransition(to: newCollection, with: coordinator)
    }

    // MARK: - UISplitViewControllerDelegate

    func splitViewController(
        _ svc: UISplitViewController,
        displayModeForExpandingToProposedDisplayMode proposedDisplayMode: UISplitViewController.DisplayMode
    ) -> UISplitViewController.DisplayMode {
        isChangingColumns = true
        return proposedDisplayMode
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) { columnsDidChange() }

    /// Collapsing to a compact width keeps the editor on top when a document is
    /// open, so rotating an iPad with a document open does not drop to the
    /// browser; otherwise it shows the browser.
    func splitViewController(
        _ svc: UISplitViewController,
        topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column
    ) -> UISplitViewController.Column {
        isChangingColumns = true
        return currentEditor != nil ? .secondary : .primary
    }

    func splitViewControllerDidCollapse(_ svc: UISplitViewController) { columnsDidChange() }

    private func columnsDidChange() {
        isChangingColumns = false
        // iOS 18 puts the editor into the window after this, and does not say so.
        DispatchQueue.main.async { [weak self] in self?.currentEditor?.resumeHeldEditing() }
    }

    // MARK: - UINavigationControllerDelegate

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        // Compact width: the editor is pushed onto the browser stack. Popping
        // back to a browser (back button / swipe) means the user dismissed the
        // open document; reset the coordinator so currentEditor and the sidebar
        // selection don't go stale — a stale editor would otherwise be re-tiled
        // (and re-opened) when the window expands back to a regular width. The
        // document itself is closed by the editor's own teardown.
        //
        // On a slow device, the news that the list is there for one document can come when the next
        // one is already on its way. Nobody can have gone back from an editor that is still to come.
        guard isCollapsed, !isChangingColumns, traitCollection.horizontalSizeClass != .regular,
              !isTransitioningDocument, currentEditor?.hasBeenShown == true,
              viewController is MyFilesViewController,
              navigationController.topViewController === viewController else { return }
        closeCurrentDocument()
    }
}
