import SwiftUI

/// The open documents of the window and the files of its folder.
struct SidebarView: View {
    let workspace: MarkdownDocumentWorkspace
    let folder: WorkspaceFolder?
    var undo: SidebarUndo?
    var actions = SidebarActions()

    @AppStorage(EditorPreferences.workspaceFolderSortKey)
    private var sort = WorkspaceFolderSort.nameAscending
    @AppStorage(EditorPreferences.workspaceFolderBrowserModeKey)
    private var browserMode = "tree"
    @State private var recentFolders: [RecentFolderMenuEntry] = []
    @State private var recentsRevision = 0
    @State private var flatList = SidebarFlatList()

    var body: some View {
        SidebarList(
            content: SidebarContent(workspace: workspace, folder: folder) { nodes in
                browserMode == "flat" ? flatList.files(in: nodes, by: sort) : nodes
            },
            folderMenu: SidebarFolderMenu(
                sort: sort, isFlat: browserMode == "flat", recentFolders: recentFolders,
                setSort: { sort = $0; actions.sortChanged() },
                setFlat: { browserMode = $0 ? "flat" : "tree" },
                togglePin: { RecentFoldersStore.shared.togglePin($0) }
            ),
            undo: undo, actions: actions
        )
        // Rows scroll under the title bar, which insets them by itself.
        .ignoresSafeArea()
        .task(id: recentsRevision) {
            // Looks up every folder on disk, which can be on a slow volume.
            let entries = await Task.detached(priority: .utility) { RecentFoldersStore.shared.menuEntries() }.value
            if !Task.isCancelled { recentFolders = entries }
        }
        .onReceive(NotificationCenter.default.publisher(for: RecentFoldersStore.didChangeNotification)) { _ in
            recentsRevision &+= 1
        }
    }
}
