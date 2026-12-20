import PlatformKit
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
    private let browser = MyFilesViewController()
    private var currentEditor: EditorViewController?
    private let makeDocument: (URL) -> MarkdownUIDocument

    private struct OpenRequest: Equatable {
        let url: URL
        let query: String?
    }

    /// The document most recently requested to open. A document's `close` is async,
    /// so a rapid switch (tap B while A is still closing) records B here and
    /// presents it once A's close completes — the editor and the persisted
    /// last-opened/selection never disagree.
    private var pendingOpen: OpenRequest?
    /// A flush-and-close → present transition is in flight.
    private var isTransitioningDocument = false
    private typealias CloseAction = (Bool, @escaping () -> Void) -> Void
    private var actionsAfterClose: [CloseAction] = []
    private var activeFileChanges = 0
    private var hasDeferredDocumentTransition = false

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

    init(makeDocument: @escaping (URL) -> MarkdownUIDocument = MarkdownUIDocument.init(fileURL:)) {
        self.makeDocument = makeDocument
        super.init(style: .doubleColumn)
        delegate = self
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
        guard traitCollection.horizontalSizeClass == .regular, currentEditor == nil else { return }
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
        if let path = EditorPreferenceStore.lastOpenedDocumentPath,
           FileManager.default.fileExists(atPath: path) {
            openDocument(URL(fileURLWithPath: path))
            return true
        }
        let recent = MyFilesStore().items(in: MyFilesStore.documentsRoot, sort: .modified, ascending: false)
        if let document = recent.first(where: { !$0.isDirectory }) {
            openDocument(document.url)
            return true
        }
        return false
    }

    /// Opens `url` in the secondary (editor) column, flushing and closing any
    /// document already open there first. On a compact width this pushes the
    /// editor onto the browser's stack; on a regular width it fills the detail
    /// column beside the browser.
    func openDocument(_ url: URL, matching query: String? = nil) {
        browser.selectedURL = url
        if !isTransitioningDocument, isDocumentOpen(url), currentEditor?.canKeepOpen == true {
            show(.secondary)
            currentEditor?.revealSearchResult(matching: query)
            return
        }
        pendingOpen = OpenRequest(url: url, query: query)
        transitionDocument()
    }

    /// Keep the outgoing editor discoverable until its last write finishes.
    /// Only the latest destination is installed. A Done tap or a disconnect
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
        editor.flushAndCloseDocument { success in
            let actions = self.actionsAfterClose
            self.actionsAfterClose.removeAll()
            guard success else {
                self.pendingOpen = nil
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
        editor.onDocumentOpened = { [weak self, weak editor] in
            guard let self, let editor, self.currentEditor === editor else { return }
            EditorPreferenceStore.lastOpenedDocumentPath = url.path
        }
        editor.onClose = { [weak self, weak editor] in
            guard let self, let editor, self.currentEditor === editor else { return }
            self.closeCurrentDocument()
        }
        editor.revealSearchResult(matching: request.query)
        currentEditor = editor
        setViewController(UINavigationController(rootViewController: editor), for: .secondary)
        show(.secondary)
    }

    func closeCurrentDocument() {
        pendingOpen = nil
        transitionDocument()
    }

    /// Receives a document handed off from another device: writes the streamed
    /// content into the local store (uniquifying the name so it can't clobber an
    /// unrelated file) and opens it. The content travels rather than the path,
    /// so a file local to the other device opens here regardless of where it
    /// lived.
    func receiveHandoff(_ payload: MarkdownHandoffPayload) {
        let base = MarkdownFileNameSanitizer.component((payload.fileName as NSString).deletingPathExtension)
        let target = browser.store.uniqueURL(
            forBaseName: base.isEmpty ? NSLocalizedString("Handoff", comment: "") : base,
            extension: "md",
            in: MyFilesStore.documentsRoot
        )
        do {
            try Data(payload.contents.utf8).write(to: target)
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

    /// Wait for the last save before touching the open file or a containing
    /// folder. A document the user is still reading follows the change.
    func changeFile(
        _ item: MyFilesItem,
        onCloseFailure: @escaping () -> Void = {},
        perform change: @escaping () -> URL?
    ) {
        changeFiles([item], onCloseFailure: onCloseFailure) { complete in
            complete([(item, change())])
        }
    }

    /// One close gate covers a whole batch. Requests that arrive while a move
    /// is in progress follow their item to its final location.
    func changeFiles(
        _ items: [MyFilesItem], onCloseFailure: @escaping () -> Void = {},
        perform change: @escaping (@escaping ([(item: MyFilesItem, destination: URL?)]) -> Void) -> Void
    ) {
        let apply: CloseAction = { canProceed, finish in
            guard canProceed else { onCloseFailure(); finish(); return }
            self.activeFileChanges += 1
            change { changed in
                if let pending = self.pendingOpen {
                    for (item, newURL) in changed {
                        guard let relative = item.relativePath(to: pending.url) else { continue }
                        self.pendingOpen = newURL.map { root in
                            OpenRequest(
                                url: relative.reduce(root) { $0.appendingPathComponent($1) },
                                query: pending.query
                            )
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
        }
        guard let open = currentOpenDocumentURL, items.contains(where: { $0.relativePath(to: open) != nil }) else {
            apply(true, {})
            return
        }
        if !isTransitioningDocument { pendingOpen = OpenRequest(url: open, query: nil) }
        actionsAfterClose.append(apply)
        transitionDocument()
    }

    private func makePlaceholderNav() -> UINavigationController {
        // Keep the (empty) navigation bar visible: a secondary nav controller
        // with a hidden bar makes the split resolve to an overlay instead of
        // tiling the sidebar beside it.
        UINavigationController(rootViewController: EditorPlaceholderViewController())
    }

    // MARK: - UISplitViewControllerDelegate

    /// Collapsing to a compact width keeps the editor on top when a document is
    /// open, so rotating an iPad with a document open does not drop to the
    /// browser; otherwise it shows the browser.
    func splitViewController(
        _ svc: UISplitViewController,
        topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column
    ) -> UISplitViewController.Column {
        currentEditor != nil ? .secondary : .primary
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
        guard isCollapsed, !isTransitioningDocument, currentEditor != nil,
              viewController is MyFilesViewController else { return }
        closeCurrentDocument()
    }
}
