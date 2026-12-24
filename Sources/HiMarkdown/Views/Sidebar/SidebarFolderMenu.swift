import AppKit

/// The menu of the folder section: new files, order, layout, and other folders.
struct SidebarFolderMenu {
    var sort = WorkspaceFolderSort.nameAscending
    var isFlat = false
    var recentFolders: [RecentFolderMenuEntry] = []
    var setSort: @MainActor (WorkspaceFolderSort) -> Void = { _ in }
    var setFlat: @MainActor (Bool) -> Void = { _ in }
    var togglePin: @MainActor (URL) -> Void = { _ in }

    @MainActor
    func menu(for folder: URL?, actions: SidebarActions) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let folder {
            let isPinned = recentFolders.contains { $0.isPinned && $0.url.isSameDocument(as: folder) }
            menu.items = [
                SidebarMenuItem(L("New Markdown File")) { actions.newFile(folder) },
                SidebarMenuItem(L("New Folder")) { actions.newFolder(folder) },
                .separator(),
                submenu(L("Sort By"), items: [
                    (L("Name"), .nameAscending), (L("Name (Z→A)"), .nameDescending),
                    (L("Date Modified (Newest)"), .dateModifiedNewest),
                    (L("Date Modified (Oldest)"), .dateModifiedOldest)
                ].map { title, order in SidebarMenuItem(title, isChecked: order == sort) { setSort(order) } }),
                submenu(L("Layout"), items: [
                    SidebarMenuItem(L("Tree"), isChecked: !isFlat) { setFlat(false) },
                    SidebarMenuItem(L("Flat List"), isChecked: isFlat) { setFlat(true) }
                ]),
                .separator(),
                SidebarMenuItem(isPinned ? L("Unpin Folder") : L("Pin Folder")) { togglePin(folder) }
            ]
        }
        menu.items += recentFoldersItems(actions)
        menu.addItem(SidebarMenuItem(L("Open Folder…")) { actions.openFolder() })
        if folder != nil { menu.addItem(SidebarMenuItem(L("Close Folder")) { actions.closeFolder() }) }
        return menu
    }

    @MainActor
    private func recentFoldersItems(_ actions: SidebarActions) -> [NSMenuItem] {
        guard !recentFolders.isEmpty else { return [.separator()] }
        return [submenu(L("Recent Folders"), items: recentFolders.map { entry in
            let item = SidebarMenuItem(entry.url.lastPathComponent) { actions.openRecentFolder(entry.url) }
            item.image = NSImage(
                systemSymbolName: entry.isPinned ? "pin.fill" : "folder", accessibilityDescription: nil
            )
            return item
        }), .separator()]
    }

    @MainActor
    private func submenu(_ title: String, items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        menu.items = items
        item.submenu = menu
        return item
    }
}

/// A menu item that runs a closure.
final class SidebarMenuItem: NSMenuItem {
    private let perform: @MainActor () -> Void

    init(
        _ title: String, isEnabled: Bool = true, isChecked: Bool = false, key: String = "",
        perform: @escaping @MainActor () -> Void
    ) {
        self.perform = perform
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        self.isEnabled = isEnabled
        state = isChecked ? .on : .off
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Not used in a nib") }

    @MainActor @objc private func run() { perform() }
}
