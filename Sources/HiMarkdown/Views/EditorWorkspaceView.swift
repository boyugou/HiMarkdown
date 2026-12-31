import AppKit
import PlatformKit
import SwiftUI

struct EditorWorkspaceView: View {
    @Binding var document: MarkdownDocument
    var openDocumentSessionIDs: Set<UUID>
    var newDocumentFocusRequest: MarkdownNewDocumentFocusRequest?
    var externalChangeWarning: ExternalChangeWarning?
    let saveConflictCopy: () -> Void
    let revertConflict: () -> Void
    @Binding var outline: Bool
    var outlineWidthChanged: (CGFloat) -> Void = { _ in }
    var documentPositions: EditorDocumentPositions?
    var workspaceReveal: WorkspaceRevealRequest?
    var onOpenLocalDocumentLink: ((URL, String?) -> Bool)?
    var folderLinks: FolderLinkActions?
    var workspaceImageAccess: WorkspaceImageAccess?
    var onOpenImageFolder: (URL) -> Void = { _ in }
    @State private var imageAccessNotice: (session: UUID, folder: URL)?
    /// Window gate/filter for the app-global selection and command
    /// notifications; see `HostingWindowBox`.
    @StateObject private var hostingWindow = HostingWindowBox()
    @AppStorage(EditorPreferences.editorWidthKey)
    private var editorWidth = EditorPreferences.defaultEditorWidth
    @AppStorage(EditorPreferences.centerEditorKey)
    private var centerEditor = EditorPreferences.defaultCenterEditor
    @AppStorage(EditorPreferences.fullWidthEditorKey)
    private var fullWidthEditor = EditorPreferences.defaultFullWidthEditor
    @AppStorage(EditorPreferences.fontSizeKey)
    private var editorFontSize = EditorPreferences.defaultFontSize
    @AppStorage(EditorPreferences.fontFamilyKey)
    private var editorFontFamily = EditorPreferences.defaultFontFamily
    @AppStorage(EditorPreferences.codeFontFamilyKey)
    private var editorCodeFontFamily = EditorPreferences.defaultCodeFontFamily
    @AppStorage(EditorPreferences.lineHeightKey)
    private var lineHeightMultiple = EditorPreferences.defaultLineHeight
    @AppStorage(EditorPreferences.codeBlockThemeKey)
    private var codeBlockThemeRaw = EditorPreferences.defaultCodeBlockTheme
    @AppStorage(EditorPreferences.codeBlockLineNumbersKey)
    private var codeBlockLineNumbers = EditorPreferences.defaultCodeBlockLineNumbers
    @AppStorage(EditorPreferences.codeBlockLineWrappingKey)
    private var codeBlockLineWrapping = EditorPreferences.defaultCodeBlockLineWrapping
    @AppStorage(EditorPreferences.codeBlockTabWidthKey)
    private var codeBlockTabWidth = EditorPreferences.defaultCodeBlockTabWidth
    @AppStorage(EditorPreferences.revealSimpleBlockMarkupKey)
    private var revealSimpleBlockMarkup = EditorPreferences.defaultRevealSimpleBlockMarkup
    @AppStorage(EditorPreferences.loadRemoteImagesKey)
    private var loadRemoteImages = EditorPreferences.defaultLoadRemoteImages
    @AppStorage(EditorPreferences.activeLineHighlightKey)
    private var activeLineHighlight = EditorPreferences.defaultActiveLineHighlight
    @AppStorage(EditorPreferences.typewriterModeKey)
    private var typewriterMode = EditorPreferences.defaultTypewriterMode
    @AppStorage(EditorPreferences.focusModeKey)
    private var focusMode = EditorPreferences.defaultFocusMode
    @AppStorage(EditorPreferences.sourceCodeModeKey)
    private var sourceCodeMode = EditorPreferences.defaultSourceCodeMode
    @AppStorage(EditorPreferences.markdownSubscriptKey)
    private var enableSubscript = EditorPreferences.defaultMarkdownSubscript
    @AppStorage(EditorPreferences.markdownSuperscriptKey)
    private var enableSuperscript = EditorPreferences.defaultMarkdownSuperscript
    @AppStorage(EditorPreferences.markdownHighlightKey)
    private var enableHighlight = EditorPreferences.defaultMarkdownHighlight
    @AppStorage(EditorPreferences.markdownInlineMathKey)
    private var enableInlineMath = EditorPreferences.defaultMarkdownInlineMath
    @AppStorage(EditorPreferences.markdownFootnotesKey)
    private var enableFootnotes = EditorPreferences.defaultMarkdownFootnotes
    @AppStorage(EditorPreferences.markdownAutolinksKey)
    private var enableAutolinks = EditorPreferences.defaultMarkdownAutolinks
    @AppStorage(EditorPreferences.markdownLatexMathDelimitersKey)
    private var enableLatexMathDelimiters =
        EditorPreferences.defaultMarkdownLatexMathDelimiters
    @AppStorage(EditorPreferences.statusBarVisibleKey)
    private var showStatusBar = EditorPreferences.defaultStatusBarVisible
    @AppStorage(ThemeStore.selectedIDKey)
    private var selectedThemeID = ""
    @AppStorage(ThemeStore.autoByAppearanceKey)
    private var autoThemeByAppearance = false
    @AppStorage(ThemeStore.lightThemeIDKey)
    private var lightThemeID = ""
    @AppStorage(ThemeStore.darkThemeIDKey)
    private var darkThemeID = ""
    // Bumped on every theme save; observed so editing the active theme's colors
    // live-refreshes the editor even in auto-by-appearance mode (where the
    // rendered theme comes from the light/dark slot, not `selectedThemeID`).
    @AppStorage(ThemeStore.userThemesRevisionKey)
    private var userThemesRevision = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var selectionStatistics: SelectionStatistics = .empty
    @State private var tableContextAvailable = false
    @State private var taskContextAvailable = false
    @State private var codeBlockContextAvailable = false
    @State private var formatAvailability: MarkdownFormatAvailability?
    /// Editor-first-responder tracking for the ⇧↩/⌘↩ menu equivalents: while
    /// the find bar or a table cell field editor has focus, those menu items
    /// disable so their key equivalents reach the focused field.
    @State private var editorFocus: MarkdownEditorFocus = .document
    @State private var showingStatistics = false
    /// Debounced document statistics for the status bar and accessibility
    /// label. `DocumentStatistics.compute` is a full parse plus several
    /// whole-text passes — seconds at multi-megabyte sizes — so reading
    /// `document.statistics` synchronously on every rebuild made each
    /// keystroke pay a second full parse. The `.task(id: document.text as NSString)`
    /// below recomputes off the main actor once the text settles; readers
    /// show the last settled counts while typing. Nil only before the first
    /// computation finishes.
    @State private var documentStatistics: DocumentStatistics?
    @State private var handoffAdvertiser = MacHandoffAdvertiser()

    var body: some View {
        let coreView = VStack(spacing: 0) {
            if let externalChangeWarning {
                ExternalChangeNotice(
                    fileExists: externalChangeWarning.fingerprint.exists,
                    hasUnsavedEdits: document.isDirty,
                    saveCopy: saveConflictCopy,
                    revert: revertConflict
                )
            }

            if showStatusBar {
                EditorToolbarView(
                    document: document,
                    selectionStatistics: selectionStatistics,
                    documentStatistics: documentStatistics
                )

                Divider()
            }

            if !sourceCodeMode, let notice = imageAccessNotice, notice.session == document.sessionID {
                LocalImageFolderNotice { onOpenImageFolder(notice.folder) }
                Divider()
            }

            editorSurface
                .overlay(alignment: .bottom) {
                    if let request = workspaceReveal, request.sessionID == document.sessionID, request.didMissSearch {
                        Label(L("No matches."), systemImage: "magnifyingglass")
                            .padding(.horizontal, Spacing.large)
                            .padding(.vertical, Spacing.small)
                            .background(.regularMaterial, in: Capsule())
                            .padding(.bottom, Spacing.xLarge)
                            .allowsHitTesting(false)
                            .task(id: ObjectIdentifier(request)) {
                                AccessibilityNotification.Announcement(L("No matches.")).post()
                                try? await Task.sleep(for: .seconds(3))
                                request.didMissSearch = false
                            }
                    }
                }
        }
        .inspector(isPresented: $outline) {
            OutlineSidebarView(
                text: document.text
            )
            .onGeometryChange(for: CGFloat.self, of: \.size.width, action: outlineWidthChanged)
            .inspectorColumnWidth(
                min: OutlineSidebarPresentation.minWidth,
                ideal: OutlineSidebarPresentation.idealWidth,
                max: OutlineSidebarPresentation.maxWidth
            )
        }
        .navigationTitle(document.displayedTitle)
        .windowDocumentState(for: document)
        // Host the Document Statistics popover here, not in EditorToolbarView:
        // the toolbar renders only when the status bar is visible (off by
        // default), so anchoring the popover there left View > Show Document
        // Statistics with no live target. A top-anchored invisible view keeps
        // it available regardless of the status bar.
        .overlay(alignment: .top) {
            Color.clear
                .frame(width: 1, height: 1)
                .popover(isPresented: $showingStatistics, arrowEdge: .bottom) {
                    // One-shot read on open: the cached synchronous value is
                    // exact for the current text and fresher than the
                    // debounced state mid-typing.
                    DocumentStatisticsView(statistics: document.statistics)
                }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $sourceCodeMode) {
                    Label(L("Source Code Mode"), systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help("\(L("Toggle plain Markdown source editing.")) (⌘/)")
                .accessibilityIdentifier("editor.sourceMode")
            }

            // Outline toggle in the window titlebar (trailing), mirroring the
            // folder-sidebar toggle the navigation split view places at the
            // leading edge. Living in the titlebar keeps both toggles always
            // available without the optional statistics bar.
            ToolbarItem(placement: .primaryAction) {
                Button {
                    outline.toggle()
                } label: {
                    Label(outline ? L("Hide outline") : L("Show outline"), systemImage: "sidebar.right")
                }
                .help(outline ? L("Hide outline") : L("Show outline"))
            }
        }

        return applyingHandoffAdvertising(applyingThemeAppearanceHandlers(applyingEditorNotificationHandlers(coreView)))
            // Debounce + off-main statistics: cancelled and restarted by every
            // text change, so the computation only runs once typing pauses.
            .task(id: document.text as NSString) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                let text = document.text
                let computed = await Task.detached(priority: .utility) {
                    DocumentStatistics.compute(for: text)
                }.value
                if !Task.isCancelled {
                    documentStatistics = computed
                }
            }
            .focusedValue(\.hiMarkdownEditorFocus, editorFocus)
            .focusedValue(\.hiMarkdownTableContextAvailable, tableContextAvailable)
            .focusedValue(\.hiMarkdownTaskContextAvailable, taskContextAvailable)
            .focusedValue(\.hiMarkdownCodeBlockContextAvailable, codeBlockContextAvailable)
            .focusedValue(\.hiMarkdownFormatAvailability, formatAvailability)
            .focusedValue(
                \.hiMarkdownDocumentFileAvailable,
                EditorDocumentLocationPolicy.documentURL(for: document) != nil
            )
    }

    private var editorSurface: some View {
        MarkdownEditorView(
            text: $document.text,
            documentURL: EditorDocumentLocationPolicy.documentURL(for: document),
            documentSessionID: document.sessionID,
            newDocumentFocusRequest: newDocumentFocusRequest,
            openDocumentSessionIDs: openDocumentSessionIDs,
            documentPositions: documentPositions,
            workspaceReveal: workspaceReveal,
            onOpenLocalDocumentLink: onOpenLocalDocumentLink,
            folderLinks: folderLinks,
            workspaceImageAccess: workspaceImageAccess,
            onImageFolderAccessNeeded: { session, folder in
                guard let session, session == document.sessionID else { return }
                imageAccessNotice = folder.map { (session, $0) }
            },
            onOpenImageFolder: onOpenImageFolder,
            lineEnding: document.lineEnding,
            renderSettings: renderSettings,
            syntaxOptions: syntaxOptions,
            behaviorOptions: behaviorOptions,
            layoutOptions: layoutOptions,
            onTableContextAvailabilityChanged: { tableContextAvailable = $0 },
            onTaskContextAvailabilityChanged: { taskContextAvailable = $0 },
            onCodeBlockContextAvailabilityChanged: { codeBlockContextAvailable = $0 },
            onFormatAvailabilityChanged: { formatAvailability = $0 },
            onEditorFocusChanged: { editorFocus = $0 }
        )
        .background(Color(nsColor: renderSettings.palette.color(.background)))
    }

    /// Applies the editor's selection-statistics observer.
    ///
    /// Zoom and column-width commands deliberately have no observer here: they
    /// mutate the app-wide font-size / column-width `@AppStorage` preference
    /// once at the command site (`AppCommandDefinition.perform`), and this
    /// view's `@AppStorage` bindings re-render from the new value. Observing
    /// per window would re-apply the step for every open window.
    private func applyingEditorNotificationHandlers(_ content: some View) -> some View {
        content
            .background(HostingWindowReader(box: hostingWindow))
            .onReceive(NotificationCenter.default.publisher(for: .hiMarkdownSelectionStatsDidChange)) { note in
                // Filter by window: these are app-global posts, and without
                // it a second window's status bar showed the first window's
                // selection counts.
                guard hostingWindow.isFromHostedWindow(note) else { return }
                selectionStatistics = (note.userInfo?[SelectionNotificationKey.statistics] as? SelectionStatistics) ??
                    .empty
            }
            .onReceive(NotificationCenter.default.publisher(for: .showHiMarkdownDocumentStatistics)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                showingStatistics = true
            }
    }

    /// Advertises the open document for Handoff: keeps the advertiser's snapshot
    /// current as the document or its name changes, and marks the activity
    /// current via the SwiftUI modifier so the system shows the continuity badge
    /// on the user's other devices.
    private func applyingHandoffAdvertising(_ content: some View) -> some View {
        content
            .onAppear { updateHandoffSnapshot() }
            .onChange(of: document.text as NSString) { _, _ in updateHandoffSnapshot() }
            .onChange(of: document.displayName) { _, _ in updateHandoffSnapshot() }
            .userActivity(MarkdownHandoffPayload.activityType) { activity in
                handoffAdvertiser.configure(activity)
            }
    }

    private func updateHandoffSnapshot() {
        let fileName: String
        if let url = EditorDocumentLocationPolicy.documentURL(for: document) {
            fileName = url.lastPathComponent
        } else {
            let base = document.displayName.isEmpty ? "Untitled" : document.displayName
            fileName = (base as NSString).pathExtension.isEmpty ? base + ".md" : base
        }
        handoffAdvertiser.update(fileName: fileName, contents: document.text)
    }

    /// Applies the app appearance whenever the theme selection or the
    /// auto-by-appearance toggle changes (and on appear). Selecting a theme that
    /// declares a fixed appearance re-skins the whole window; toggling
    /// auto-by-appearance switches between that forcing and following the system.
    /// Split out so the notification chain above stays within the type-checker's
    /// bound. See `AppAppearanceMode`.
    private func applyingThemeAppearanceHandlers(_ content: some View) -> some View {
        content
            .onChange(of: selectedThemeID) { _, _ in AppAppearanceMode.applyStored() }
            .onChange(of: autoThemeByAppearance) { _, _ in AppAppearanceMode.applyStored() }
            .onAppear { AppAppearanceMode.applyStored() }
    }

    private var renderSettings: EditorRenderSettings {
        let theme = selectedTheme
        // An explicit user font preference wins; otherwise the theme's own
        // font (if any) gives it a typographic identity beyond color.
        let bodyFont = editorFontFamily.isEmpty ? (theme.bodyFontName ?? "") : editorFontFamily
        let codeFont = editorCodeFontFamily.isEmpty ? (theme.codeFontName ?? "") : editorCodeFontFamily
        return EditorPreferences.settings(
            fontSize: editorFontSize,
            lineHeight: lineHeightMultiple,
            codeBlockTheme: CodeBlockTheme(rawValue: codeBlockThemeRaw) ?? .auto,
            showsCodeBlockLineNumbers: codeBlockLineNumbers,
            wrapsCodeBlockLines: codeBlockLineWrapping,
            codeBlockTabWidth: codeBlockTabWidth,
            fontFamily: bodyFont,
            codeFontFamily: codeFont,
            palette: ThemePalette(
                theme: theme,
                contrastBoost: colorSchemeContrast == .increased
            ),
            revealsSimpleBlockMarkupOnFocus: revealSimpleBlockMarkup,
            loadsRemoteImages: loadRemoteImages
        )
    }

    /// The active color theme. With auto-by-appearance off, this is the single
    /// persisted selection; with it on, the light or dark slot's theme is chosen
    /// by the current `colorScheme`, which tracks the system appearance and
    /// re-renders this view on a day/night switch. The `@AppStorage` properties
    /// for the slot ids and the toggle are observed so edits re-render too.
    private var selectedTheme: EditorTheme {
        _ = (autoThemeByAppearance, lightThemeID, darkThemeID, selectedThemeID, userThemesRevision)
        return ThemeStore().activeTheme(systemIsDark: colorScheme == .dark)
    }

    private var syntaxOptions: MarkdownSyntaxOptions {
        MarkdownSyntaxOptions(
            subscriptText: enableSubscript,
            superscript: enableSuperscript,
            highlight: enableHighlight,
            inlineMath: enableInlineMath,
            footnotes: enableFootnotes,
            autolinks: enableAutolinks,
            latexMathDelimiters: enableLatexMathDelimiters
        )
    }

    private var behaviorOptions: EditorBehaviorOptions {
        EditorBehaviorOptions(
            sourceCodeMode: sourceCodeMode,
            typewriterMode: typewriterMode,
            focusMode: focusMode,
            activeLineHighlight: activeLineHighlight
        )
    }

    private var layoutOptions: EditorLayoutOptions {
        EditorLayoutOptions(
            preferredLineWidth: editorWidth,
            centersTextColumn: centerEditor,
            usesFullWidth: fullWidthEditor
        )
    }
}

private struct EditorToolbarView: View {
    let document: MarkdownDocument
    var selectionStatistics: SelectionStatistics = .empty
    /// The debounced counts from `EditorWorkspaceView`; nil only before the
    /// first computation, where the presentation falls back to the cached
    /// synchronous read.
    var documentStatistics: DocumentStatistics?

    private var selectionStatusText: String {
        let words = selectionStatistics.words
        let chars = selectionStatistics.characters
        let wordClause = String(format: L(words == 1 ? "%d word" : "%d words"), words)
        let charClause = String(format: L(chars == 1 ? "%d char" : "%d chars"), chars)
        return String(format: L("%@ · %@ selected"), wordClause, charClause)
    }

    var body: some View {
        let presentation = EditorToolbarPresentation(
            document: document,
            statistics: documentStatistics
        )

        HStack(spacing: Spacing.large) {
            // The filename is shown in the window title; the toolbar shows only
            // the live status (word/char count, reading time, path) to avoid the
            // duplicated title.
            HStack(spacing: Spacing.small) {
                if presentation.showsUnsavedChangesIndicator {
                    Circle()
                        .fill(.secondary)
                        .frame(width: 6, height: 6)
                        .accessibilityLabel(L("Unsaved changes"))
                }

                Text(presentation.statusLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(presentation.statusHelp)

                if !selectionStatistics.isEmpty {
                    Text(selectionStatusText)
                        .font(.caption)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                        .help(L("Word and character count of the current selection"))
                        .accessibilityLabel(selectionStatusText)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(presentation.accessibilityLabel)

            Spacer()
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.medium)
    }
}
