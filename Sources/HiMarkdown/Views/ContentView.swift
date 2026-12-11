import AppKit
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(EditorPreferences.saveUntitledByDefaultKey) var saveUntitledByDefault = EditorPreferences.defaultSaveUntitledByDefault

    @State var workspace = MarkdownDocumentWorkspace()
    @State var pendingTableCellChanges = false
    /// The folder browsed in the sidebar, or `nil` when no folder is open.
    @State var workspaceFolder: WorkspaceFolder?
    /// Watches the open folder so external file changes refresh the tree.
    @State var workspaceFolderWatcher = WorkspaceFolderWatcher()
    /// Whether the Quick Open (⌘⇧P) palette is showing.
    @State var quickOpenPresented = false
    /// Whether the Find in Folder (⌘⇧F) palette is showing.
    @State var findInFolderPresented = false
    /// Pre-filled Find in Folder query (set when a #hashtag is ⌘-clicked).
    @State var findInFolderInitialQuery = ""
    @State var documentSessionState = DocumentSessionState()
    @State var alertState = AppAlertState()
    /// Gates broadcast commands to this window; see `HostingWindowBox`.
    @StateObject var hostingWindow = HostingWindowBox()
    let workspaceFolderRefreshGeneration = WorkspaceFolderRefreshGeneration()
    let externalChangeScanGeneration = ExternalChangeScanGeneration()
    let lastAutoSaveAlertFingerprint = AutoSaveAlertFingerprint()
    @State var externalChangeWarningState = ExternalChangeWarningState()
    /// Controls the workspace tab sidebar's visibility. Hidden by default
    /// while only a single document is open (a fresh window or a one-file
    /// edit shouldn't take up screen real estate with a one-row tab list);
    /// auto-shows when the user opens a second document, and stays visible
    /// once shown so the user can collapse it back manually.
    @State var sidebarVisibility: NavigationSplitViewVisibility = .detailOnly

    /// Read-only convenience for the currently active tab; mutations should go
    /// through `workspace` so the active tab's slot in the documents array is
    /// updated and SwiftUI re-renders the sidebar.
    var document: MarkdownDocument {
        get { workspace.activeDocument }
        nonmutating set { workspace.activeDocument = newValue }
    }

    /// The binding remains tied to its session across tab changes.
    private var activeDocumentBinding: Binding<MarkdownDocument> {
        let snapshot = workspace.activeDocument
        return Binding(
            get: { workspace.documents.first { $0.sessionID == snapshot.sessionID } ?? snapshot },
            set: { workspace.replaceDocument(sessionID: snapshot.sessionID, with: $0) }
        )
    }
    let documentAccessService = DocumentAccessService()
    let unsavedChangesPrompt = UnsavedChangesPrompt()
    let documentRevertPrompt = DocumentRevertPrompt()
    let openDocumentPanelPresenter = OpenDocumentPanelPresenter()
    let workspaceFolderService = WorkspaceFolderService()
    let titlebarRenameService = TitlebarRenameService()
    let saveDocumentPanelPresenter = SaveDocumentPanelPresenter()
    let crashRecoveryStore = CrashRecoveryStore()
    let recoveryDraftScheduler = RecoveryDraftScheduler()
    let autoSaveScheduler = AutoSaveScheduler()
    var recoveryDraftController: RecoveryDraftController {
        RecoveryDraftController(store: crashRecoveryStore)
    }
    var externalChangeController: ExternalChangeController {
        ExternalChangeController(
            hasExternalChanges: documentAccessService.hasExternalChanges,
            externalChangeWarning: documentAccessService.externalChangeWarning
        )
    }
    var documentSaveController: DocumentSaveController {
        DocumentSaveController(saveDocument: documentAccessService.save)
    }
    var documentSaveAsController: DocumentSaveAsController {
        DocumentSaveAsController(saveDocument: documentAccessService.save)
    }
    var backgroundAutoSaveWriter: BackgroundAutoSaveWriter {
        let resolver = NewFileDefaultFolderResolver(
            automaticDirectory: UntitledDocumentAutosaveDestination.defaultAutosaveDirectory
        )
        let destination = UntitledDocumentAutosaveDestination(autosaveDirectory: resolver.directory)
        return documentAccessService.makeBackgroundAutoSaveWriter(
            untitledAutosaveURL: { try destination.url(forSessionID: $0.sessionID) }
        )
    }
    var discardedDocumentCleanupController: DiscardedDocumentCleanupController {
        DiscardedDocumentCleanupController(crashRecoveryStore: crashRecoveryStore)
    }
    var savedDocumentCleanupController: SavedDocumentCleanupController {
        SavedDocumentCleanupController(crashRecoveryStore: crashRecoveryStore)
    }
    /// The unsaved-changes prompt with debounced autosave held while it is open: a
    /// write that landed meanwhile would save the edits the user may be discarding.
    var promptForUnsavedChangesHoldingAutoSave: @MainActor (MarkdownDocument) -> UnsavedChangesDecision {
        { document in
            autoSaveScheduler.suspend()
            defer { autoSaveScheduler.resume() }
            return unsavedChangesPrompt.decision(for: document)
        }
    }
    var documentReplacementController: DocumentReplacementController {
        DocumentReplacementController(
            promptForUnsavedChanges: promptForUnsavedChangesHoldingAutoSave,
            saveDocument: saveCurrentDocument,
            discardDocument: cleanupDiscardedDocument
        )
    }
    var documentOpenController: DocumentOpenController {
        DocumentOpenController(loadDocument: documentAccessService.load)
    }

    var body: some View {
        let coreView = NavigationSplitView(columnVisibility: $sidebarVisibility) {
            SidebarView(
                workspace: workspace,
                onSelectDocument: activateDocument(id:),
                onAddDocument: { addDocument() },
                onCloseDocument: closeDocument(at:),
                workspaceFolder: workspaceFolder,
                onOpenFolder: openWorkspaceFolder,
                onCloseFolder: closeWorkspaceFolder,
                onOpenFile: openFileFromWorkspaceFolder,
                onNewFile: newFileInWorkspaceFolder,
                onNewFolder: newFolderInWorkspaceFolder,
                onRevealInFinder: revealInFinder,
                onCopyPath: copyPathToPasteboard,
                onRename: renameWorkspaceFile,
                onDuplicate: duplicateWorkspaceFile,
                onMoveToTrash: moveWorkspaceFileToTrash,
                onSortChanged: refreshWorkspaceFolder,
                onOpenFolderURL: { openWorkspaceFolder(at: $0) }
            )
        } detail: {
            if documentSessionState.shouldShowWelcome(for: document) {
                WelcomeView()
            } else {
                EditorWorkspaceView(
                    document: activeDocumentBinding,
                    externalChangeWarning: externalChangeWarningState.lastWarning
                )
            }
        }
        .alert(alertState.title, isPresented: errorBinding) {
            Button(L("OK"), role: .cancel) {
                alertState.updatePresentation(isPresented: false)
            }
        } message: {
            Text(alertState.message)
        }

        return applyingNotificationHandlers(coreView)
        .background(HostingWindowReader(box: hostingWindow))
        .focusedValue(\.hiMarkdownWorkspaceFolderAvailable, workspaceFolder != nil)
        .focusedValue(\.hiMarkdownRecentlyClosedDocumentAvailable, !workspace.recentlyClosedDocuments.isEmpty)
        .focusedValue(\.hiMarkdownCloseableDocumentAvailable, !workspace.isLoneEmptyDefault)
        .focusedValue(\.hiMarkdownRevertableDocumentAvailable, workspace.canRevertActiveDocument)
        .focusedSceneValue(\.hiMarkdownDocumentOpen, !documentSessionState.shouldShowWelcome(for: document))
        .focusedSceneValue(\.hiMarkdownSaveableDocumentsAvailable, pendingTableCellChanges || workspace.hasSaveableDocuments)
        .focusedValue(\.hiMarkdownMultipleDocumentsAvailable, workspace.documents.count > 1)
        .sheet(isPresented: $quickOpenPresented) {
            QuickOpenView(
                files: WorkspaceQuickOpen.flattenFiles(workspaceFolder?.nodes ?? []),
                workspaceRoot: workspaceFolder?.url,
                recentURLs: RecentDocumentsStore.shared.urls,
                onOpen: { url in
                    quickOpenPresented = false
                    openFileFromWorkspaceFolder(url)
                },
                onCancel: { quickOpenPresented = false }
            )
        }
        .sheet(isPresented: $findInFolderPresented) {
            FindInFolderView(
                search: searchWorkspaceFolder,
                onOpenMatch: openWorkspaceSearchMatch,
                onCancel: { findInFolderPresented = false },
                initialQuery: findInFolderInitialQuery
            )
        }
        .onChange(of: workspace.activeDocument) { _, updatedDocument in
            externalChangeWarningState.update(for: updatedDocument)
            requestAutoSave(for: updatedDocument)
            persistRecoveryDraft(for: updatedDocument)
        }
        .onChange(of: sidebarVisibility) { _, visibility in
            if let folder = workspaceFolder {
                workspaceFolderService.rememberSidebarVisibility(visibility != .detailOnly, for: folder.url)
            }
        }
        .onAppear {
            restoreLaunchStateAfterExternalOpenDelivery()
        }
        .onDisappear {
            flushAutoSave()
            flushRecoveryDraft()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                checkForExternalFileChanges()
            } else {
                flushAutoSave()
                flushRecoveryDraft()
            }
        }
        .windowCloseGuard {
            shouldCloseWindow()
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { alertState.isPresented },
            set: { isPresented in
                if !isPresented {
                    alertState.updatePresentation(isPresented: false)
                }
            }
        )
    }
}

#Preview {
    ContentView()
}
