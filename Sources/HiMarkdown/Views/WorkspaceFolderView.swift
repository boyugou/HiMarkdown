import PlatformKit
import SwiftUI

/// The workspace folder browser shown at the top of the sidebar. Displays the
/// opened folder's Markdown file tree (directories disclose their children via
/// `OutlineGroup`); clicking a file row opens it through `onOpenFile`. When no
/// folder is open it shows a single "Open Folder…" affordance.
struct WorkspaceFolderView: View {
    let folder: WorkspaceFolder?
    let activeFileURL: URL?
    let onOpenFolder: () -> Void
    let onCloseFolder: () -> Void
    let onOpenFile: (URL) -> Void
    var onOpenFileInNewWindow: (URL) -> Void = { _ in }
    var onNewFile: (URL) -> Void = { _ in }
    var onNewFolder: (URL) -> Void = { _ in }
    var onRevealInFinder: (URL) -> Void = { _ in }
    var onCopyPath: (URL) -> Void = { _ in }
    var onRename: (URL) -> Void = { _ in }
    var onDuplicate: (URL) -> Void = { _ in }
    var onMoveToTrash: (URL) -> Void = { _ in }
    /// Called after the user picks a new sort order, so the owner can rebuild
    /// the tree (which reads the persisted order).
    var onSortChanged: () -> Void = {}
    /// Opens a specific folder URL chosen from the Recent Folders menu.
    var onOpenFolderURL: (URL) -> Void = { _ in }

    @AppStorage(EditorPreferences.workspaceFolderSortKey)
    private var sortRaw = WorkspaceFolderSort.nameAscending
        .rawValue
    @AppStorage(EditorPreferences.workspaceFolderBrowserModeKey)
    private var browserMode = "tree"
    @State private var recentFolders: [RecentFolderMenuEntry] = []
    @State private var pinState: RecentFolderMenuEntry?
    @State private var recentsRevision = 0

    private struct RecentsRequest: Equatable {
        let folderURL: URL?
        let revision: Int
    }

    private var currentSort: WorkspaceFolderSort { WorkspaceFolderSort(rawValue: sortRaw) ?? .nameAscending }

    private var sortBinding: Binding<WorkspaceFolderSort> {
        Binding(
            get: { currentSort },
            set: { sortRaw = $0.rawValue; onSortChanged() }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let folder {
                if folder.nodes.isEmpty {
                    Text(L("No Markdown files in this folder."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Spacing.xLarge)
                        .padding(.bottom, Spacing.medium)
                } else if browserMode == "flat" {
                    List {
                        ForEach(WorkspaceFolderTree.flattenedFiles(folder.nodes, by: currentSort)) { node in
                            row(for: node)
                        }
                    }
                    .listStyle(.sidebar)
                    .frame(minHeight: 120, maxHeight: 280)
                } else {
                    List {
                        OutlineGroup(folder.nodes, children: \.children) { node in
                            row(for: node)
                        }
                    }
                    .listStyle(.sidebar)
                    .frame(minHeight: 120, maxHeight: 280)
                }
            }
        }
        .task(id: RecentsRequest(folderURL: folder?.url, revision: recentsRevision)) {
            let folderURL = folder?.url
            let worker = Task.detached(priority: .utility) {
                let store = RecentFoldersStore.shared
                let entries = store.menuEntries()
                let pin = folderURL.map { RecentFolderMenuEntry(url: $0, isPinned: store.isPinned($0)) }
                return (entries, pin)
            }
            let (entries, pin) = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            recentFolders = entries
            pinState = pin
        }
        .onReceive(NotificationCenter.default.publisher(for: RecentFoldersStore.didChangeNotification)) { _ in
            recentsRevision &+= 1
        }
    }

    private var header: some View {
        HStack {
            Text(folder?.name ?? L("Folder"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if folder == nil {
                Menu {
                    Button(L("Open Folder…"), action: onOpenFolder)
                    recentFoldersMenu
                } label: {
                    Image(systemName: "folder.badge.plus").imageScale(.small)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L("Open Folder…"))
                .accessibilityLabel(L("Open folder"))
            } else {
                Menu {
                    if let folder {
                        Button(L("New Markdown File")) { onNewFile(folder.url) }
                        Button(L("New Folder")) { onNewFolder(folder.url) }
                        Divider()
                    }
                    Picker(L("Sort By"), selection: sortBinding) {
                        Text(L("Name")).tag(WorkspaceFolderSort.nameAscending)
                        Text(L("Name (Z→A)")).tag(WorkspaceFolderSort.nameDescending)
                        Text(L("Date Modified (Newest)")).tag(WorkspaceFolderSort.dateModifiedNewest)
                        Text(L("Date Modified (Oldest)")).tag(WorkspaceFolderSort.dateModifiedOldest)
                    }
                    Picker(L("Layout"), selection: $browserMode) {
                        Text(L("Tree")).tag("tree")
                        Text(L("Flat List")).tag("flat")
                    }
                    Divider()
                    if let folder, let pinState, pinState.url == folder.url {
                        Button(pinState.isPinned ? L("Unpin Folder") : L("Pin Folder")) {
                            RecentFoldersStore.shared.togglePin(pinState.url)
                        }
                    }
                    recentFoldersMenu
                    Divider()
                    Button(L("Open Folder…"), action: onOpenFolder)
                    Button(L("Close Folder"), action: onCloseFolder)
                } label: {
                    Image(systemName: "ellipsis.circle").imageScale(.small)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L("Folder options"))
                .accessibilityLabel(L("Folder options"))
            }
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.medium)
    }

    /// A "Recent Folders" submenu listing pinned-then-recent folders (pinned
    /// marked with a pin glyph); selecting one opens it. Empty when there is no
    /// history, in which case nothing is shown.
    @ViewBuilder
    private var recentFoldersMenu: some View {
        if !recentFolders.isEmpty {
            Menu(L("Recent Folders")) {
                ForEach(recentFolders) { entry in
                    Button {
                        onOpenFolderURL(entry.url)
                    } label: {
                        Label(entry.url.lastPathComponent, systemImage: entry.isPinned ? "pin.fill" : "folder")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(for node: WorkspaceFileNode) -> some View {
        if node.isDirectory {
            Label(node.name, systemImage: "folder")
                .lineLimit(1)
                .truncationMode(.middle)
                .contextMenu {
                    Button(L("New Markdown File")) { onNewFile(node.url) }
                    Button(L("New Folder")) { onNewFolder(node.url) }
                    Divider()
                    commonRowActions(for: node.url)
                }
        } else {
            Button {
                onOpenFile(node.url)
            } label: {
                Label(node.name, systemImage: "doc.text")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .fontWeight(node.url == activeFileURL ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(L("Open")) { onOpenFile(node.url) }
                Button(L("Open in New Window")) { onOpenFileInNewWindow(node.url) }
                Divider()
                commonRowActions(for: node.url)
            }
        }
    }

    @ViewBuilder
    private func commonRowActions(for url: URL) -> some View {
        Button(L("Rename…")) { onRename(url) }
        Button(L("Duplicate")) { onDuplicate(url) }
        Button(L("Reveal in Finder")) { onRevealInFinder(url) }
        Button(L("Copy Path")) { onCopyPath(url) }
        Divider()
        Button(L("Move to Trash"), role: .destructive) { onMoveToTrash(url) }
    }
}
