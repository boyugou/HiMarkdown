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
    private let document: MarkdownUIDocument
    /// Internal (not private) so the outline panel extension in its own file can
    /// reach the controller's heading/scroll API.
    // No trait context exists yet at property-init time; viewDidLoad's
    // applyReaderSettings() call rebuilds this with a Dynamic-Type-scaled
    // size before anything is shown to the user, so this transient default
    // is never visible.
    let controller = MarkdownEditorController(renderSettings: EditorPreferenceStore.themedRenderSettings())

    /// The open document's file URL, exposed for the Handoff activity.
    var documentFileURL: URL { document.fileURL }

    private var optionsBarButton: UIBarButtonItem?

    /// Leading "Done" (save-and-close). Shown only when the split is collapsed
    /// (compact width / iPhone), where it is the way back to My Files; in an
    /// expanded iPad split the document is persistently tiled beside the sidebar,
    /// so a prominent close button is redundant chrome and is hidden.
    private lazy var doneBarButton = UIBarButtonItem(
        barButtonSystemItem: .done, target: self, action: #selector(closeDocument)
    )

    // Document outline panel (see EditorViewController+Outline). The trailing
    // constraint pins the text view to the view edge until the panel slides in.
    var textTrailingConstraint: NSLayoutConstraint?
    var outlineVC: DocumentOutlineViewController?
    var outlineContainer: UIView?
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
    private var pendingSearchQuery: String?
    private var hasAppeared = false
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

    var onDocumentOpened: (() -> Void)?

    private var isDocumentReady: Bool {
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
            // Top pins below the hosting navigation bar (in the safe area); the
            // bottom runs to the view edge so the keyboard inset can extend under
            // the home indicator.
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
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
        navigationItem.title = document.fileURL.deletingPathExtension().lastPathComponent
        navigationItem.largeTitleDisplayMode = .never
        updateLeadingItem()
        let options = makeOptionsButton()
        options.accessibilityIdentifier = "editor.options"
        optionsBarButton = options
        let shareButton = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            primaryAction: UIAction { [weak self] _ in self?.shareDocument() }
        )
        shareButton.accessibilityLabel = NSLocalizedString("Share", comment: "")
        let outlineButton = UIBarButtonItem(
            image: UIImage(systemName: "sidebar.right"),
            primaryAction: UIAction { [weak self] _ in self?.toggleOutline() }
        )
        outlineButton.accessibilityLabel = NSLocalizedString("Outline", comment: "")
        // Right-to-left: options (•••) sits outermost, then Share, then the
        // outline toggle nearest the content it reveals.
        navigationItem.rightBarButtonItems = [options, shareButton, outlineButton]

        // Update visible heading rows as the user reads or edits the document.
        controller.onOutlineChange = { [weak self] in self?.refreshOutlineIfVisible() }
        controller.onRequestImageInsertion = { [weak self] in self?.presentImagePicker() }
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
        controller.documentURL = document.fileURL
        controller.onSourceChange = { [weak self] source in
            guard let self, self.canKeepOpen else { return }
            if !self.document.source.isLiterallyEqual(to: source) {
                self.document.source = source
                self.document.updateChangeCount(.done)
            }
        }

        // The user-activity carries the open file so the document can be handed
        // off to another device (resolved by SceneDelegate / the browser).
        userActivity = makeHandoffActivity()

        // iCloud lifecycle: a revert from a remote sync pushes the new source
        // into the editor (preserving the caret when possible), and conflicts
        // resolve by keeping the current version. Save errors surface.
        document.onSourceReload = { [weak self] newSource in
            guard let self, self.isDocumentReady else { return }
            let selection = self.controller.textView.selectedRange
            self.controller.source = newSource
            let length = (newSource as NSString).length
            self.controller.textView.selectedRange = NSRange(
                location: min(selection.location, length), length: 0
            )
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(documentStateChanged),
            name: UIDocument.stateChangedNotification, object: document
        )
    }

    /// Shows the leading Done item only in a collapsed split (where it returns to
    /// My Files); hides it in an expanded iPad split. Defaults to showing it when
    /// there is no split (e.g. the editor presented modally) so a close path
    /// always exists.
    private func updateLeadingItem() {
        let collapsed = splitViewController?.isCollapsed ?? true
        navigationItem.leftBarButtonItem = collapsed ? doneBarButton : nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        // A split collapse/expand (rotation, iPad multitasking) flips whether the
        // Done item belongs in the bar.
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
        onDocumentOpened?()
        // A new (empty) document opens ready to type; an existing
        // one waits for a deliberate tap so its content is read
        // first.
        let testFocus = ProcessInfo.processInfo.environment["HIMARKDOWN_OPEN_SAMPLE"] != nil
        // The browser seeds new files with "# \n", so empty-only
        // never matched and a fresh document didn't focus.
        let isFreshTemplate = document.source.isEmpty || document.source == "# \n"
        if isFreshTemplate || testFocus {
            controller.textView.becomeFirstResponder()
            if document.source == "# \n" {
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
        revealPendingSearchResult()
    }

    func revealSearchResult(matching query: String?) {
        pendingSearchQuery = query
        revealPendingSearchResult()
    }

    private func revealPendingSearchResult() {
        guard isDocumentReady, hasAppeared, let query = pendingSearchQuery else { return }
        pendingSearchQuery = nil
        let source = controller.source
        guard let match = MyFilesSearchEngine.match(query, in: source) else { return }
        let range = NSRange(match, in: source)
        controller.scrollToSourceLocation(range.location)
        controller.textView.flashSearchMatch(range)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        adaptOutlineToWindow()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        adaptOutlineToWindow(restoringPreference: true)
        revealPendingSearchResult()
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
        if isBeingDismissed || isMovingFromParent {
            flushAndCloseDocument()
        }
    }

    /// The editor's options menu: share the document and adjust the reader text
    /// size (persisted across documents and relaunches).
    private func makeOptionsButton() -> UIBarButtonItem {
        // Share is its own nav-bar button; the menu keeps the less-frequent
        // actions (find, text size).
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
            self?.presentSettings()
        }
        let textSize = UIMenu(
            title: NSLocalizedString("Text Size", comment: ""),
            image: UIImage(systemName: "textformat.size"),
            children: [textSizeActions]
        )
        // Deferred + uncached so the checkmarks reflect the CURRENT stored
        // values each time the menu opens. Em dashes only applies when smart
        // punctuation is on, so it is disabled until then.
        let punctuation = UIDeferredMenuElement.uncached { [weak self] completion in
            let smart = UIAction(
                title: NSLocalizedString("Smart Punctuation", comment: ""),
                image: UIImage(systemName: "quote.opening"),
                state: EditorPreferenceStore.smartPunctuation ? .on : .off
            ) { _ in
                EditorPreferenceStore.smartPunctuation.toggle()
                self?.controller.smartPunctuationEnabled = EditorPreferenceStore.smartPunctuation
            }
            let emDashes = UIAction(
                title: NSLocalizedString("Prefer Em Dashes", comment: ""),
                image: UIImage(systemName: "minus"),
                attributes: EditorPreferenceStore.smartPunctuation ? [] : .disabled,
                state: EditorPreferenceStore.preferEmDashes ? .on : .off
            ) { _ in
                EditorPreferenceStore.preferEmDashes.toggle()
                self?.controller.preferEmDashes = EditorPreferenceStore.preferEmDashes
            }
            completion([smart, emDashes])
        }
        let export = UIMenu(
            title: NSLocalizedString("Export", comment: ""),
            image: UIImage(systemName: "square.and.arrow.up.on.square"),
            children: exportActions()
        )
        // Quick text-size nudges stay on the menu for one-tap access; the full
        // Settings sheet (theme, size, typing) sits in its own group below.
        let quickActions = UIMenu(title: "", options: .displayInline, children: [find, statistics, export, textSize])
        let preferences = UIMenu(title: "", options: .displayInline, children: [settings, punctuation])
        let menu = UIMenu(children: [quickActions, preferences])
        return UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: menu)
    }

    /// A single export choice: its menu title, SF Symbol, and the render-and-share
    /// operation. One descriptor list backs both the options-menu Export submenu
    /// and the ⌘⇧E action sheet, so both offer the same set through the same
    /// `shareRendered` path.
    private struct ExportChoice {
        let title: String
        let symbol: String
        let run: (EditorViewController) -> Void
    }

    private var exportChoices: [ExportChoice] {
        [
            ExportChoice(
                title: NSLocalizedString("Share as HTML", comment: ""),
                symbol: "chevron.left.forwardslash.chevron.right"
            ) { editor in
                editor.shareRendered { try DocumentExport.htmlFileURL(source: $0, title: $1, documentURL: $2) }
            },
            ExportChoice(title: NSLocalizedString("Share as PDF", comment: ""), symbol: "doc.richtext") { editor in
                editor.shareRendered { try await DocumentExport.pdfFileURL(source: $0, title: $1, documentURL: $2) }
            },
            ExportChoice(title: NSLocalizedString("Share as EPUB", comment: ""), symbol: "book") { editor in
                editor.shareRendered { try await DocumentExport.epubFileURL(source: $0, title: $1, documentURL: $2) }
            },
        ]
    }

    private func exportActions() -> [UIAction] {
        exportChoices.map { choice in
            UIAction(title: choice.title, image: UIImage(systemName: choice.symbol)) { [weak self] _ in
                guard let self else { return }
                choice.run(self)
            }
        }
    }

    /// The ⌘⇧E entry point: the options menu's Export submenu is only reachable
    /// by opening the menu, so the keyboard shortcut presents the same choices as
    /// an action sheet anchored to the options button.
    func presentExportOptions() {
        let sheet = UIAlertController(
            title: NSLocalizedString("Export", comment: ""),
            message: nil,
            preferredStyle: .actionSheet
        )
        for choice in exportChoices {
            sheet.addAction(UIAlertAction(title: choice.title, style: .default) { [weak self] _ in
                guard let self else { return }
                choice.run(self)
            })
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = optionsBarButton
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }

    /// The ⌘N entry point: creation lives on the file browser (a sibling split
    /// column), reached through the workspace split coordinator.
    func requestNewDocument() {
        (splitViewController as? WorkspaceSplitViewController)?.rootBrowser.createDocument()
    }

    /// Presents the reader settings sheet (theme, text size, typing). Changes
    /// apply live to the open editor via `applyReaderSettings`.
    private func presentSettings() {
        let settingsView = MarkdownSettingsView(
            onApply: { [weak self] in self?.applyReaderSettings() },
            onDone: { [weak self] in self?.dismiss(animated: true) }
        )
        let host = UIHostingController(rootView: settingsView)
        host.modalPresentationStyle = .formSheet
        // A presented sheet takes its appearance from the window, not the
        // presenter's override, so pin it to the theme too — otherwise a dark
        // theme leaves the editor chrome dark but the sheet stranded in light.
        host.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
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
        while true {
            switch fileState {
            case .opening(let opening):
                guard await opening.value else { throw CocoaError(.fileReadUnknown) }
            case .closing(let closing):
                _ = await closing.value
            case .ready:
                guard !document.documentState.contains(.editingDisabled) else { throw CocoaError(.fileWriteUnknown) }
                let view = controller.textView
                if view.markedTextRange != nil { view.unmarkText() }
                let suffix = MarkdownDocumentAppender.suffix(
                    LineEnding.lf.normalizedTextForSaving(text),
                    after: controller.source
                )
                let end = NSRange(location: view.textStorage.length, length: 0)
                controller.apply(replacementRange: end, replacementString: suffix, selectedAfter: view.selectedRange)
                let saved = await withCheckedContinuation { continuation in
                    document.autosave { continuation.resume(returning: $0) }
                }
                guard saved else { throw CocoaError(.fileWriteUnknown) }
                return true
            case .closed, .unopened:
                return false
            }
        }
    }

    /// Rebuilds the editor's renderer with the latest stored reader settings
    /// (theme + size) and pins the editor's appearance to the theme's side, so a
    /// settings change is reflected without reopening the document.
    private func applyReaderSettings() {
        controller.smartPunctuationEnabled = EditorPreferenceStore.smartPunctuation
        controller.preferEmDashes = EditorPreferenceStore.preferEmDashes
        let settings = EditorPreferenceStore.themedRenderSettings(scaledFor: traitCollection)
        controller.updateRenderSettings(settings)
        viewIfLoaded?.backgroundColor = settings.palette.color(.background)
        let style = EditorPreferenceStore.selectedThemeInterfaceStyle
        overrideUserInterfaceStyle = style
        // Pin the whole window (sidebar + editor) to the theme so the two columns
        // stay coherent rather than splitting light/dark down the middle.
        (splitViewController as? WorkspaceSplitViewController)?.applyThemeAppearance()
        // Keep the open settings sheet in step with the theme it is changing.
        presentedViewController?.overrideUserInterfaceStyle = style
    }

    /// Saves the latest edits, then presents the system share sheet for the
    /// document file so it can be sent to other apps or saved elsewhere.
    private func shareDocument() {
        controller.commitPendingInput()
        document.save(to: document.fileURL, for: .forOverwriting) { [weak self] success in
            MainActor.assumeIsolated {
                guard let self, self.isDocumentReady else { return }
                guard success else { self.presentSaveFailure(); return }
                let activity = UIActivityViewController(
                    activityItems: [self.document.fileURL],
                    applicationActivities: nil
                )
                activity.popoverPresentationController?.barButtonItem = self.optionsBarButton
                activity.popoverPresentationController?.sourceView = self.view
                self.present(activity, animated: true)
            }
        }
    }

    /// Renders the current source through `makeFile` and presents the share
    /// sheet for the produced file.
    private func shareRendered(_ makeFile: @escaping @MainActor @Sendable (String, String, URL?) async throws -> URL) {
        controller.commitPendingInput()
        let title = document.fileURL.deletingPathExtension().lastPathComponent
        let source = controller.source
        let documentURL = document.fileURL
        Task { @MainActor [weak self] in
            do {
                let url = try await makeFile(source, title, documentURL)
                guard let self else { return }
                let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                activity.popoverPresentationController?.barButtonItem = self.optionsBarButton
                activity.popoverPresentationController?.sourceView = self.view
                self.present(activity, animated: true)
            } catch {
                guard let self else { return }
                let alert = UIAlertController(
                    title: NSLocalizedString("Couldn't export the document", comment: ""),
                    message: error.localizedDescription,
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private func shareRendered(_ makeFile: @escaping @MainActor @Sendable (String, String, URL?) throws -> URL) {
        let asyncMakeFile: @MainActor @Sendable (String, String, URL?) async throws
            -> URL = { source, title, documentURL in
                try makeFile(source, title, documentURL)
            }
        shareRendered(asyncMakeFile)
    }

    /// All callers share the in-flight final save. Keep the editor and its
    /// draft alive until UIKit returns, even if its window is being removed.
    func flushAndCloseDocument(completion: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        let opening: Task<Bool, Never>?
        switch fileState {
        case .closed, .unopened:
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
            let success = wasOpened
                ? await withCheckedContinuation { continuation in
                    document.close { continuation.resume(returning: $0) }
                }
                : true
            fileState = success ? .closed : .ready
            updateDocumentInteraction()
            if !success {
                if opening != nil { showOpenedDocument() }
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
    }

    @objc private func documentStateChanged() {
        let state = document.documentState
        // Stop accepting edits while the document is mid-save/close so the user
        // isn't typing into a buffer the save queue is concurrently reading.
        updateDocumentInteraction()

        if isDocumentReady, state.contains(.inConflict) {
            // Fold the live buffer into the document before resolving, so the
            // user's unsaved edits are part of the kept "current" version rather
            // than discarded in favor of the last autosave.
            controller.commitPendingInput()
            let source = controller.source
            if !document.source.isLiterallyEqual(to: source) {
                document.source = source
                document.updateChangeCount(.done)
            }
            document.resolveConflictKeepingCurrent()
        }
        // Skip when something is already presented (a share sheet or a prior
        // alert): presenting over it would log "presentation in progress" and
        // drop the alert. The document stays in .savingError, so a later state
        // change re-surfaces it once the editor is clear.
        if isDocumentReady, state.contains(.savingError) { presentSaveFailure() }
    }

    private func presentSaveFailure() {
        guard presentedViewController == nil, viewIfLoaded?.window != nil else { return }
        let alert = UIAlertController(
            title: NSLocalizedString("Couldn't save the document", comment: ""),
            message: NSLocalizedString(
                "Your latest edits may not be persisted. Check iCloud or device storage.",
                comment: ""
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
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
                if EditorPreferenceStore.lastOpenedDocumentPath == self.document.fileURL.path {
                    EditorPreferenceStore.lastOpenedDocumentPath = nil
                }
                onClose()
            } else {
                self.dismiss(animated: true)
            }
        })
        present(alert, animated: true)
    }
}
