import AppKit
import SwiftUI

struct ContentView: View {
    /// The identity the system keeps with the window and gives back to it at
    /// the next launch.
    @Binding var restoredWindowID: UUID?
    @State var documentWindow: DocumentWindow
    let documentWindows: DocumentWindows
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(EditorPreferences.saveUntitledByDefaultKey)
    var saveUntitledByDefault = EditorPreferences.defaultSaveUntitledByDefault

    @State var workspace = MarkdownDocumentWorkspace()
    @State var documentOpenRequests: DocumentOpenRequests
    @State var linkedHeading: WorkspaceHeadingReveal?
    @State var newDocumentFocusRequest: MarkdownNewDocumentFocusRequest?
    @State var pendingTableCellChanges = false
    /// The folder browsed in the sidebar, or `nil` when no folder is open.
    @State var workspaceFolder: WorkspaceFolder?
    /// What was moved or renamed in the sidebar.
    @State var workspaceImageAccessRevision: UInt64 = 0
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
    @StateObject var hostingWindow = HostingWindowBox(receivesExternalFiles: true)
    let workspaceFolderRefreshGeneration = WorkspaceFolderRefreshGeneration()
    @State var externalChangeScanGeneration = ExternalChangeScanGeneration()
    let lastAutoSaveAlertFingerprint = AutoSaveAlertFingerprint()
    @State var externalChangeWarningState = ExternalChangeWarningState()
    /// The sidebar starts hidden in a fresh window; a folder or a second
    /// document brings it.
    @State var sideColumns = SideColumns()
    @State var hidesSidebarByChoice = false
    @AppStorage(EditorPreferences.outlineVisibleKey)
    var outlineVisible = EditorPreferences.defaultOutlineVisible

    /// The document in the active tab.
    var document: MarkdownDocument {
        get { workspace.activeDocument }
        nonmutating set { workspace.activeDocument = newValue }
    }

    let documentAccessService: DocumentAccessService
    let prompts: DocumentPrompts
    let documentRevertPrompt = DocumentRevertPrompt()
    let openDocumentPanelPresenter = OpenDocumentPanelPresenter()
    let workspaceFolderService = WorkspaceFolderService()
    let crashRecoveryStore: CrashRecoveryStore
    let startupRestoration: StartupDocumentRestoreCoordinator
    @State var recoveryDraftScheduler = RecoveryDraftScheduler()
    @State var autoSaveScheduler = AutoSaveScheduler()

    init(
        windowID: Binding<UUID?> = .constant(nil),
        documentWindows: DocumentWindows = .shared,
        documentOpenRequests: DocumentOpenRequests = DocumentOpenRequests(),
        documentAccessService: DocumentAccessService = DocumentAccessService(),
        crashRecoveryStore: CrashRecoveryStore = CrashRecoveryStore(),
        startupRestoration: StartupDocumentRestoreCoordinator = .shared,
        prompts: DocumentPrompts = DocumentPrompts()
    ) {
        _restoredWindowID = windowID
        _documentWindow = State(initialValue: DocumentWindow(id: windowID.wrappedValue ?? UUID()))
        self.documentWindows = documentWindows
        _documentOpenRequests = State(initialValue: documentOpenRequests)
        self.documentAccessService = documentAccessService
        self.crashRecoveryStore = crashRecoveryStore
        self.startupRestoration = startupRestoration
        self.prompts = prompts
    }

    var showsWelcome: Bool { documentSessionState.shouldShowWelcome(for: document) }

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
        DocumentSaveAsController(saveDocument: documentAccessService.saveAs)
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

    var documentOpenController: DocumentOpenController {
        DocumentOpenController(loadDocument: documentAccessService.loadAtPath)
    }

    var body: some View {
        let coreView = workspaceSplitView
            .alert(alertState.title, isPresented: errorBinding) {
                Button(L("OK"), role: .cancel) {
                    alertState.updatePresentation(isPresented: false)
                }
            } message: {
                Text(alertState.message)
            }

        return observingOpenDocumentChanges(applyingNotificationHandlers(coreView), scenePhase: scenePhase)
            .background(HostingWindowReader(box: hostingWindow))
            .focusedSceneValue(\.hiMarkdownWorkspaceFolderAvailable, workspaceFolder != nil)
            .focusedSceneValue(\.hiMarkdownRecentlyClosedDocumentAvailable, !workspace.recentlyClosedDocuments.isEmpty)
            .focusedSceneValue(\.hiMarkdownRevertableDocumentAvailable, workspace.canRevertActiveDocument)
            .focusedSceneValue(\.hiMarkdownDocumentOpen, !showsWelcome)
            .focusedSceneValue(
                \.hiMarkdownSaveableDocumentsAvailable,
                pendingTableCellChanges || workspace.hasSaveableDocuments
            )
            .focusedSceneValue(\.hiMarkdownMultipleDocumentsAvailable, workspace.documents.count > 1)
            .sheet(isPresented: $quickOpenPresented) {
                QuickOpenView(
                    files: WorkspaceQuickOpen.flattenFiles(workspaceFolder?.nodes ?? []),
                    workspaceRoot: workspaceFolder?.url,
                    recentPaths: RecentDocumentsStore.shared.pathsForRanking,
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
                    workspaceRoot: workspaceFolder?.url,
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
            .onAppear(perform: registerWindow)
            .onChange(of: outlineVisible) { outlineChoiceChanged() }
            .onChange(of: showsWelcome, initial: true) {
                sideColumns.wantsOutline = outlineVisible && !showsWelcome
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.width, action: windowWidthChanged)
            .onChange(of: windowSessionContent) { documentWindows.saveSession(of: documentWindow) }
            .task {
                await restoreLaunchStateAfterExternalOpenDelivery()
            }
            .onDisappear {
                newDocumentFocusRequest?.invalidate()
                documentOpenRequests.cancelPendingRequests()
                workspaceFolderWatcher.stop()
                flushAutoSave()
                flushRecoveryDraft()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    checkForExternalFileChanges()
                } else {
                    flushAutoSave()
                    flushRecoveryDraft()
                    documentWindows.saveSession(of: documentWindow)
                }
            }
            .windowCloseGuard(
                willDecide: { documentWindows.fileWork.sendDocuments(of: documentWindow) },
                willClose: {
                    discardFocusedCellEdit()
                    documentWindows.unregister(documentWindow)
                },
                autoSave: autoSaveScheduler,
                planClose: planWindowClose
            )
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
