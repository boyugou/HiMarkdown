import EditorKit
import MarkdownCore
import MarkdownRender
import SwiftUI
import UIKit

/// Hosts the WYSIWYG editor for one open `MarkdownUIDocument`. Opens the
/// document (coordinated read), binds its source to the editor, and writes edits
/// back through the document so `UIDocument` autosave persists them. A Done
/// button closes the document and returns to the browser.
final class EditorViewController: UIViewController {
    let document: MarkdownUIDocument
    /// The person wants to settle the versions of this document another time.
    var hasPostponedConflict = false
    var isLookingAtVersions = false
    weak var versionQuestion: UIAlertController?
    /// See `EditorViewController+Saving`.
    var savingDelay: Task<Void, Never>?
    var firstUnsavedChange: ContinuousClock.Instant?
    var hasReportedSaveFailure = false
    /// Internal (not private) so the outline panel extension in its own file can
    /// reach the controller's heading/scroll API.
    // No trait context exists yet at property-init time; viewDidLoad's
    // applyReaderSettings() call rebuilds this with a Dynamic-Type-scaled
    // size before anything is shown to the user, so this transient default
    // is never visible.
    let controller = MarkdownEditorController(renderSettings: EditorPreferenceStore.themedRenderSettings())

    /// The open document's file URL, exposed for the Handoff activity.
    var documentFileURL: URL { document.fileURL }

    private(set) var optionsBarButton: UIBarButtonItem?
    private(set) var shareBarButton: UIBarButtonItem?
    private(set) var outlineBarButton: UIBarButtonItem?

    /// Leading "Done" (save-and-close). Shown only when the split is collapsed
    /// (compact width / iPhone), where it is the way back to My Files; in an
    /// expanded iPad split the document is persistently tiled beside the sidebar,
    /// so a prominent close button is redundant chrome and is hidden.
    private lazy var filesBarButton: UIBarButtonItem = {
        let button = UIBarButtonItem(
            image: UIImage(systemName: "chevron.backward"), style: .plain, target: self,
            action: #selector(closeDocument)
        )
        button.accessibilityLabel = L("My Files")
        button.accessibilityIdentifier = "editor.files"
        return button
    }()

    // Document outline panel (see EditorViewController+Outline). The trailing
    // constraint pins the text view to the view edge until the panel slides in.
    var textTrailingConstraint: NSLayoutConstraint?
    var outlineVC: DocumentOutlineViewController?
    var outlineContainer: UIView?
    /// Whether the window is changing its columns, which takes the editor off the
    /// screen for a moment.
    var isMovingWithinWindow: () -> Bool = { false }
    var heldEditing: EditingPlace?
    var outlineWidthConstraint: NSLayoutConstraint?
    var lastOutlineInlineAvailability: Bool?
    // Each open document keeps its own layout when another window changes the default.
    var wantsInlineOutline = EditorPreferenceStore.outlineVisible {
        didSet { EditorPreferenceStore.outlineVisible = wantsInlineOutline }
    }

    private enum FileState {
        case unopened, opening(Task<Bool, Never>), ready, closing(Task<Bool, Never>), closed
    }

    private var fileState = FileState.unopened
    var pendingReveal: DocumentReveal?

    /// A long document takes a while to become a PDF. The Share button turns into a
    /// spinner meanwhile.
    var isExporting = false {
        didSet {
            guard isExporting != oldValue else { return }
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            shareBarButton?.customView = isExporting ? spinner : nil
        }
    }

    /// See `EditorViewController+Naming`.
    var followsTitle = false
    var namingDelay: Task<Void, Never>?
    /// The last rename from here. It can wait until other files have moved.
    var renaming: Task<(any Error)?, Never>?
    /// The document closes for a change that refers to its present name.
    private(set) var closesWithItsName = false
    /// The app just made this file for a new note.
    var newNote: NewNote?
    var linkSearch: Task<Void, Never>?
    private(set) var hasAppeared = false
    /// Whether it has begun to come onto the screen, now or before.
    private(set) var hasBeenShown = false
    private let openingIndicator = UIActivityIndicatorView(style: .medium)

    var canKeepOpen: Bool {
        switch fileState {
        case .closed, .closing: false
        default: true
        }
    }

    var isAwaitingFirstRead: Bool {
        switch fileState {
        case .unopened, .opening: true
        default: false
        }
    }

    /// The outside files and folders that the app may use.
    var locations = OutsideLocations.shared
    var hasOfferedPictureFolder = false
    var onFolderChosen: ((URL) -> Void)?

    var onDocumentOpened: (() -> Void)?
    var onOpeningFailed: (() -> Void)?

    var isDocumentReady: Bool {
        if case .ready = fileState { return true }
        return false
    }

    init(document: MarkdownUIDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Applies the theme's forced light/dark appearance (or leaves it
        // adaptive for System) and rebuilds render settings now that a real
        // trait collection exists, so the Dynamic-Type-scaled body size is
        // correct from the very first frame rather than the un-scaled
        // default the stored property initializer had to use.
        applyReaderSettings()

        let textView = controller.textView
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        // The trailing constraint is held so the outline panel can re-pin the
        // text view to its leading edge when it slides in.
        let textTrailing = textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        textTrailingConstraint = textTrailing
        NSLayoutConstraint.activate([
            // Text runs beneath the bar at the top and the home indicator.
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textTrailing
        ])

        openingIndicator.translatesAutoresizingMaskIntoConstraints = false
        openingIndicator.hidesWhenStopped = true
        view.addSubview(openingIndicator)
        NSLayoutConstraint.activate([
            openingIndicator.centerXAnchor.constraint(equalTo: textView.centerXAnchor),
            openingIndicator.centerYAnchor.constraint(equalTo: textView.centerYAnchor)
        ])

        // The editor is hosted in a navigation controller (the split view's
        // secondary column, or a wrapper when presented), so its chrome lives on
        // the shared navigation bar via `navigationItem` rather than a private
        // bar — that composes correctly when the editor is pushed on a compact
        // width instead of stacking two bars.
        updateLocation()
        navigationItem.largeTitleDisplayMode = .never
        updateLeadingItem()
        let options = makeOptionsButton()
        options.accessibilityIdentifier = "editor.options"
        optionsBarButton = options
        let shareButton = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            menu: makeShareMenu()
        )
        shareButton.accessibilityLabel = NSLocalizedString("Share", comment: "")
        shareBarButton = shareButton
        let outlineButton = UIBarButtonItem(
            image: UIImage(systemName: "sidebar.right"),
            primaryAction: UIAction { [weak self] _ in self?.toggleOutline() }
        )
        outlineButton.accessibilityLabel = NSLocalizedString("Outline", comment: "")
        outlineButton.accessibilityIdentifier = "editor.outline"
        outlineBarButton = outlineButton
        // Right-to-left: options (•••) sits outermost, then Share, then the
        // outline toggle nearest the content it reveals.
        navigationItem.rightBarButtonItems = [options, shareButton, outlineButton]

        // Update visible heading rows as the user reads or edits the document.
        controller.onOutlineChange = { [weak self] in self?.refreshOutlineIfVisible() }
        controller.onRequestImageInsertion = { [weak self] in self?.presentImagePicker() }
        controller.localPictures.onMissingPermission = { [weak self] in self?.offerPictureFolder() }
        controller.onRequestLinkEdit = { [weak self] link in self?.presentLinkEditor(for: link) }
        controller.onRequestNewLink = { [weak self] link in self?.presentNewLinkForm(for: link) }
        controller.canOpenLinkedDocument = { [weak self] url in self?.canOpenLinkedDocument(url) ?? false }
        controller.onOpenLinkedDocument = { [weak self] url, heading in
            self?.openLinkedDocument(url, heading: heading)
        }
        controller.onFollowWikilink = { [weak self] in self?.followWikilink($0) }
        offerWikilinkNames()
        controller.onPasteImage = { [weak self] image in
            self?.writeAndInsertImage(data: image.data, fileExtension: image.fileExtension, pastedImage: image)
        }
        // Document-level shortcuts fired from the editor text view (⌘N / ⌘⇧E)
        // route here so New/Export stay reachable while the editor holds focus.
        controller.onRequestNewDocument = { [weak self] in self?.requestNewDocument() }
        controller.onRequestExport = { [weak self] in self?.presentExportOptions() }

        // Drag-and-drop into the editor text (images → sibling-file reference,
        // web URLs → `[title](url)`, text → sanitized paste). See
        // EditorViewController+DragDrop.
        setUpEditorDropInteraction()

        // m12: keep the caret visible above the keyboard — UITextView does
        // not auto-inset for it.
        textView.keyboardDismissMode = .interactive
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardFrameWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )

        // Write committed edits back into the document and flag it dirty so
        // autosave persists them.
        controller.onSourceChange = { [weak self] source in
            guard let self, self.canKeepOpen else { return }
            if !self.document.source.isLiterallyEqual(to: source) {
                self.document.source = source
                self.document.updateChangeCount(.done)
                self.titleMayHaveChanged()
                self.saveSoon()
            }
        }

        document.commitPendingInput = { [weak self] in
            guard let self, self.isDocumentReady else { return }
            self.controller.commitPendingInput()
        }
        document.onSourceReload = { [weak self] in self?.takeIn($0) }
        document.onCompetingVersion = { [weak self] in self?.askAboutVersionsIfNeeded() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(documentStateChanged),
            name: UIDocument.stateChangedNotification, object: document
        )
    }

    /// The name and place of the file, at first and after it moved elsewhere.
    func updateLocation() {
        showName()
        controller.documentURL = document.fileURL
        // The user-activity carries the open file so the document can be handed
        // off to another device (resolved by SceneDelegate / the browser).
        userActivity = makeHandoffActivity()
    }

    /// Shows the leading Back item only in a collapsed split (where it returns to
    /// My Files); hides it in an expanded iPad split. Defaults to showing it when
    /// there is no split (e.g. the editor presented modally) so a close path
    /// always exists.
    private func updateLeadingItem() {
        let collapsed = splitViewController?.isCollapsed ?? true
        navigationItem.leftBarButtonItem = collapsed ? filesBarButton : nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        // A split collapse/expand (rotation, iPad multitasking) flips whether the
        // Back item belongs in the bar.
        updateLeadingItem()
        if isViewLoaded, previousTraitCollection?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            adaptOutlineToWindow()
        }
        // A live system text-size change (Settings or Control Center, app still
        // running) must re-scale the editor's body size — every other rendered
        // point size derives from it, so one re-render picks up the new size
        // uniformly.
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
            || previousTraitCollection?.accessibilityContrast != traitCollection.accessibilityContrast {
            applyReaderSettings()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasBeenShown = true
        updateLeadingItem()
        startOpeningIfNeeded()
    }

    private func startOpeningIfNeeded() {
        guard case .unopened = fileState else { return }
        let opening = Task { @MainActor in
            let success = await withCheckedContinuation { continuation in
                document.open { continuation.resume(returning: $0) }
            }
            // A newer close owns teardown and will await this same read.
            guard case .opening = fileState else { return success }
            let prepared = success ? await controller.parseCache.prepareForOpening(document.source) : nil
            // A file switch or close may have taken ownership while the parser ran.
            guard case .opening = fileState else { return success }
            fileState = success ? .ready : .closed
            openingIndicator.stopAnimating()
            updateDocumentInteraction()
            if success { showOpenedDocument(prepared: prepared) } else { presentOpenFailure() }
            return success
        }
        fileState = .opening(opening)
        updateDocumentInteraction()
        // Local reads usually finish before the next frame. Slow coordinated
        // reads get visible feedback while the title and Done stay in place.
        Task { @MainActor [weak self] in
            try await Task.sleep(for: .milliseconds(200))
            guard let self, case .opening = fileState else { return }
            openingIndicator.startAnimating()
        }
    }

    private func showOpenedDocument(prepared: MarkdownOpeningParse? = nil) {
        controller.replaceSource(document.source, prepared: prepared)
        startFollowingTitle()
        onDocumentOpened?()
        // A new (empty) document opens ready to type; an existing
        // one waits for a deliberate tap so its content is read
        // first.
        let testFocus = ProcessInfo.processInfo.environment["HIMARKDOWN_OPEN_SAMPLE"] != nil
        // The browser seeds new files with "# \n", so empty-only
        // never matched and a fresh document didn't focus.
        let isFreshTemplate = document.source.isEmpty || document.source == MyFilesStore.newNote
        if isFreshTemplate || testFocus {
            controller.textView.becomeFirstResponder()
            if document.source == MyFilesStore.newNote {
                controller.textView.selectedRange = NSRange(location: 2, length: 0)
            }
            // Launch seam: place the caret at a given offset so a
            // construct (e.g. a `$$…$$` block) opens active for
            // headless screenshot verification.
            if let raw = ProcessInfo.processInfo.environment["HIMARKDOWN_CARET"],
               let location = Int(raw) {
                let length = (controller.source as NSString).length
                controller.textView.selectedRange = NSRange(location: min(location, length), length: 0)
            }
            // Launch seam: select a "location,length" source range and
            // scroll it into view, so a headless screenshot can capture
            // the selection highlight painted across a block-image
            // carrier (table / math) — the verification behind whether
            // UITextView's selection rendering leaves a tint gap over
            // such glyphs the way AppKit's does.
            if let raw = ProcessInfo.processInfo.environment["HIMARKDOWN_SELECT"] {
                let parts = raw.split(separator: ",").compactMap { Int($0) }
                if parts.count == 2 {
                    let docLength = (controller.source as NSString).length
                    let location = min(max(0, parts[0]), docLength)
                    let selectionLength = min(max(0, parts[1]), docLength - location)
                    let range = NSRange(location: location, length: selectionLength)
                    controller.textView.selectedRange = range
                    controller.textView.scrollRangeToVisible(range)
                }
            }
        }
        performPendingReveal()
        askAboutVersionsIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        adaptOutlineToWindow()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        adaptOutlineToWindow(restoringPreference: true)
        resumeHeldEditing()
        performPendingReveal()
        askAboutVersionsIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        hasAppeared = false
        // Going away for good — dismissed (modal fallback), popped (compact
        // back), or removed from its parent (an editor replacement) — rather than
        // transiently detached during a split collapse/expand. `view.window ==
        // nil` conflated the latter with teardown and could close a live
        // document mid-transition; `isMovingFromParent` / `isBeingDismissed` name
        // the real teardown. Scene disconnect is handled in SceneDelegate.
        if isBeingDismissed || isMovingFromParent, !isMovingWithinWindow() {
            flushAndCloseDocument()
        }
    }

    /// The editor's options menu: share the document and adjust the reader text
    /// size (persisted across documents and relaunches).
    private func makeOptionsButton() -> UIBarButtonItem {
        let find = UIAction(
            title: NSLocalizedString("Find & Replace…", comment: ""),
            image: UIImage(systemName: "magnifyingglass")
        ) { [weak self] _ in
            self?.controller.presentSystemFind()
        }
        let statistics = UIAction(
            title: NSLocalizedString("Statistics", comment: ""),
            image: UIImage(systemName: "chart.bar.doc.horizontal")
        ) { [weak self] _ in
            self?.presentStatistics()
        }
        let textSizeActions = UIDeferredMenuElement.uncached { [weak self] completion in
            let size = EditorPreferenceStore.bodyFontSize
            let larger = UIAction(
                title: NSLocalizedString("Larger Text", comment: ""),
                image: UIImage(systemName: "textformat.size.larger"),
                attributes: size >= EditorPreferenceStore.maxBodyFontSize ? .disabled : []
            ) { [weak self] _ in
                self?.controller.increaseBodyFontSize()
            }
            let smaller = UIAction(
                title: NSLocalizedString("Smaller Text", comment: ""),
                image: UIImage(systemName: "textformat.size.smaller"),
                attributes: size <= EditorPreferenceStore.minBodyFontSize ? .disabled : []
            ) { [weak self] _ in
                self?.controller.decreaseBodyFontSize()
            }
            let reset = UIAction(
                title: NSLocalizedString("Reset Text Size", comment: ""),
                image: UIImage(systemName: "arrow.counterclockwise"),
                attributes: size == EditorRenderSettings.default.bodyFontSize ? .disabled : []
            ) { [weak self] _ in
                self?.controller.resetBodyFontSize()
            }
            completion([larger, smaller, reset])
        }
        let settings = UIAction(
            title: NSLocalizedString("Settings…", comment: ""),
            image: UIImage(systemName: "gearshape")
        ) { [weak self] _ in
            (self?.splitViewController as? WorkspaceSplitViewController)?.presentSettings()
        }
        let textSize = UIMenu(
            title: NSLocalizedString("Text Size", comment: ""),
            image: UIImage(systemName: "textformat.size"),
            children: [textSizeActions]
        )
        let menu = UIMenu(children: [
            UIMenu(options: .displayInline, children: [find, statistics, textSize]),
            UIMenu(options: .displayInline, children: [settings])
        ])
        return UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: menu)
    }

    /// The ⌘N entry point: creation lives on the file browser (a sibling split
    /// column), reached through the workspace split coordinator.
    func requestNewDocument() {
        (splitViewController as? WorkspaceSplitViewController)?.rootBrowser.createDocument()
    }

    /// Presents the document statistics (words, characters, structure, reading
    /// time) computed from the current source via the shared `DocumentStatistics`.
    private func presentStatistics() {
        let stats = DocumentStatistics.compute(for: controller.source)
        let view = DocumentStatisticsView(statistics: stats) { [weak self] in self?.dismiss(animated: true) }
        let host = UIHostingController(rootView: view)
        host.modalPresentationStyle = .formSheet
        host.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }

    /// An intent can reach this editor while its coordinated read or close is
    /// pending. Return false when the file has been handed back to disk.
    func appendToLiveDocument(_ text: String) async throws -> Bool {
        loadViewIfNeeded()
        startOpeningIfNeeded()
        var pauses = 0
        while true {
            switch fileState {
            case .opening(let opening):
                guard await opening.value else { throw CocoaError(.fileReadUnknown) }
            case .closing(let closing):
                _ = await closing.value
            case .ready where document.documentState.contains(.editingDisabled):
                // The system pauses editing for a moment, such as while the file is renamed elsewhere.
                guard pauses < 50 else { throw CocoaError(.fileWriteUnknown) }
                pauses += 1
                try await Task.sleep(for: .milliseconds(100))
            case .ready:
                let view = controller.textView
                if view.markedTextRange != nil { view.unmarkText() }
                let suffix = MarkdownDocumentAppender.suffix(
                    LineEnding.lf.normalizedTextForSaving(text),
                    after: controller.source
                )
                try controller.appendDocumentSuffix(suffix)
                guard await saveNow() else { throw CocoaError(.fileWriteUnknown) }
                return true
            case .closed, .unopened:
                return false
            }
        }
    }

    /// Rebuilds the editor's renderer with the latest stored reader settings
    /// (theme + size) and pins the editor's appearance to the theme's side, so a
    /// settings change is reflected without reopening the document.
    func applyReaderSettings() {
        controller.smartPunctuationEnabled = EditorPreferenceStore.smartPunctuation
        controller.preferEmDashes = EditorPreferenceStore.preferEmDashes
        controller.typingHelp.caretDidMove()
        let settings = EditorPreferenceStore.themedRenderSettings(scaledFor: traitCollection)
        controller.updateRenderSettings(settings)
        viewIfLoaded?.backgroundColor = settings.palette.color(.background)
        let style = EditorPreferenceStore.selectedThemeInterfaceStyle
        overrideUserInterfaceStyle = style
        // Pin the whole window (sidebar + editor) to the theme so the two columns
        // stay coherent rather than splitting light/dark down the middle.
        (splitViewController as? WorkspaceSplitViewController)?.applyThemeAppearance()
    }

    /// All callers share the in-flight final save. Keep the editor and its
    /// draft alive until UIKit returns, even if its window is being removed.
    /// The file keeps its name with `keepsName`, for a change that already refers to it.
    func flushAndCloseDocument(
        keepsName: Bool = false, completion: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) {
        if keepsName { closesWithItsName = true }
        Trace.log("flush \(document.fileURL.lastPathComponent) \(fileState)")
        let opening: Task<Bool, Never>?
        switch fileState {
        case .closed, .unopened:
            // Nobody saw this note, so there is nothing to save in it.
            if case .unopened = fileState, let newNote, !keepsName {
                let file = document.fileURL
                Task.detached { MyFilesStore().discardIfWithoutText(newNote, at: file) }
            }
            fileState = .closed
            completion?(true)
            return
        case .closing(let closing):
            if let completion { Task { completion(await closing.value) } }
            return
        case .opening(let task):
            opening = task
        case .ready:
            opening = nil
            controller.commitPendingInput()
            viewIfLoaded?.endEditing(true)
        }

        let closing = Task { @MainActor in
            let wasOpened = await opening?.value ?? true
            Trace.log("was opened \(wasOpened)")
            // `close` waits more than half a second before it writes changes. Saving first
            // brings the list back at once; `close` still reports text that was not saved.
            if wasOpened, document.hasUnsavedChanges { _ = await saveKeepingEveryVersion() }
            // After the text is safe, because another move can keep the name waiting.
            Trace.log("saved")
            if closesWithItsName { namingDelay?.cancel() } else { await takeNameFromTitle() }
            Trace.log("named")
            // Nothing gives a document another name after it has closed.
            _ = await renaming?.value
            // With the name, links of the note to itself can have changed.
            if wasOpened, document.hasUnsavedChanges { _ = await saveKeepingEveryVersion() }
            let success = wasOpened
                ? await withCheckedContinuation { continuation in
                    document.close { continuation.resume(returning: $0) }
                }
                : true
            Trace.log("closed \(success)")
            fileState = success ? .closed : .ready
            if !success { closesWithItsName = false }
            if success, let newNote, !closesWithItsName {
                let file = document.fileURL
                await Task.detached { MyFilesStore().discardIfWithoutText(newNote, at: file) }.value
            }
            Trace.log("discarded")
            updateDocumentInteraction()
            if !success {
                if opening != nil { showOpenedDocument() } else { takeIn(document.source) }
                presentSaveFailure()
            }
            return success
        }
        fileState = .closing(closing)
        openingIndicator.stopAnimating()
        updateDocumentInteraction()
        if let completion { Task { completion(await closing.value) } }
    }

    var onClose: (() -> Void)?
    /// The document has another name because of its title, or because somebody has typed it here.
    var onRename: ((_ old: URL, _ new: URL) -> Void)?

    @objc private func closeDocument() {
        if let onClose {
            onClose()
        } else {
            flushAndCloseDocument { [weak self] success in
                if success { self?.dismiss(animated: true) }
            }
        }
    }

    private func updateDocumentInteraction() {
        let ready = isDocumentReady && !document.documentState.contains(.editingDisabled)
        controller.textView.isEditable = ready
        controller.textView.isUserInteractionEnabled = ready
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = ready }
    }

    @objc private func keyboardFrameWillChange(_ note: Notification) {
        // Multi-scene iPad: another scene's keyboard must not inset (and
        // scroll) this editor.
        if let isLocal = note.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool, !isLocal { return }
        guard let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }
        let textView = controller.textView
        // Bail when off-window (covered by a share sheet, or the scene
        // backgrounded): the keyboard isn't ours to inset for, and the
        // coordinate conversion below is unreliable without a window.
        guard textView.window != nil else { return }
        // adjustedContentInset already carries the bottom safe area
        // (automatic behavior on an edge-pinned scroll view); subtract it so
        // the keyboard inset is not double-counted by the home-indicator
        // height.
        let overlap = max(
            0,
            textView.bounds.maxY - textView.convert(frame, from: nil).minY - textView.safeAreaInsets.bottom
        )
        textView.contentInset.bottom = overlap
        textView.verticalScrollIndicatorInsets.bottom = overlap
        if controller.activeCellField != nil {
            controller.updateActiveCellEditorViewport()
        } else if overlap > 0, textView.isFirstResponder {
            textView.scrollRangeToVisible(textView.selectedRange)
        }
        controller.wikilinkNames.place()
    }

    @objc private func documentStateChanged() {
        let state = document.documentState
        // Stop accepting edits while the document is mid-save/close so the user
        // isn't typing into a buffer the save queue is concurrently reading.
        updateDocumentInteraction()

        if isDocumentReady, state.contains(.inConflict) {
            // The version on this device is the text in the editor, with the edits
            // that are not saved yet.
            controller.commitPendingInput()
            let source = controller.source
            if !document.source.isLiterallyEqual(to: source) {
                document.source = source
                document.updateChangeCount(.done)
            }
            askAboutVersionsIfNeeded()
        }
    }

    private func presentOpenFailure() {
        let alert = UIAlertController(
            title: NSLocalizedString("Couldn't open the document", comment: ""),
            message: nil,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default) { [weak self] _ in
            guard let self else { return }
            // In the split, the editor is the (non-presented) secondary column, so
            // dismiss() no-ops and would strand it. Route back through the split
            // to restore the placeholder, and forget the unreadable file so a
            // relaunch doesn't retry it forever.
            if let onClose = self.onClose {
                self.onOpeningFailed?()
                onClose()
            } else {
                self.dismiss(animated: true)
            }
        })
        present(alert, animated: true)
    }
}
