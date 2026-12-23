import AppKit
import SwiftUI

/// The sidebar as one native source list: the open documents above the files
/// of the folder, with one selection, the arrow keys, type-to-select, and
/// dragging, as in the sidebars of the system's apps.
struct SidebarList: NSViewRepresentable {
    let content: SidebarContent
    let folderMenu: SidebarFolderMenu
    let undo: SidebarUndo?
    let actions: SidebarActions

    func makeCoordinator() -> SidebarListController { SidebarListController() }

    func makeNSView(context: Context) -> NSScrollView {
        let controller = context.coordinator
        controller.folderMenu = folderMenu
        controller.actions = actions
        controller.outline.fileUndo = undo
        let scrollView = controller.makeScrollView()
        controller.show(content)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.folderMenu = folderMenu
        context.coordinator.actions = actions
        context.coordinator.outline.fileUndo = undo
        context.coordinator.show(content)
    }
}

@MainActor
final class SidebarListController: NSObject {
    var folderMenu = SidebarFolderMenu()
    var actions = SidebarActions()
    let outline = SidebarOutlineView()
    private var content: SidebarContent?
    /// The row of the active document in the folder, if the folder contains it.
    private var activeFile: SidebarItem?
    private var items = SidebarItems()
    /// A file can have a row in both sections. The selection stays in the one
    /// the person used last.
    private var prefersFolderRow = false

    func makeScrollView() -> NSScrollView {
        let column = NSTableColumn(identifier: .init("name"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.headerView = nil
        outline.style = .sourceList
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.backgroundColor = .clear
        outline.setAccessibilityLabel(L("Sidebar"))

        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(rowClicked)
        outline.activateSelection = { [weak self] in self?.activateSelectedRow() }
        outline.lostFocus = { [weak self] in self?.selectActiveDocument() }
        outline.undoFileChange = { [weak self] in self?.actions.undo() }
        outline.redoFileChange = { [weak self] in self?.actions.redo() }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        outline.menu = menu
        outline.registerForDraggedTypes([.fileURL])
        outline.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        outline.setDraggingSourceOperationMask([.copy, .link], forLocal: false)

        let scrollView = NSScrollView()
        scrollView.documentView = outline
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        return scrollView
    }

    func show(_ next: SidebarContent) {
        guard next != content else { return }
        let isOtherDocument = next.activeDocument != content?.activeDocument
        let isOtherFile = next.activeURL != content?.activeURL || next.folder != content?.folder
        let selected = selectedItem
        content = next
        let hasMoved = items.update(to: next)
        if isOtherFile { activeFile = next.activeURL.flatMap { items.file($0) } }
        if hasMoved {
            outline.reloadData()
            items.sections.forEach { outline.expandItem($0) }
        } else {
            reconfigureVisibleRows()
        }
        // Someone browsing with the arrow keys keeps the place.
        if !isOtherDocument, let selected, outline.row(forItem: selected) >= 0 {
            select(selected)
        } else {
            selectActiveDocument()
        }
    }

    private var selectedItem: SidebarItem? { outline.item(atRow: outline.selectedRow) as? SidebarItem }

    private func select(_ item: SidebarItem?) {
        let row = item.map { outline.row(forItem: $0) } ?? -1
        guard row != outline.selectedRow else { return }
        guard row >= 0 else { return outline.deselectAll(nil) }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
    }

    private func selectActiveDocument() {
        let file = activeFile.flatMap { outline.row(forItem: $0) >= 0 ? $0 : nil }
        let document = content?.activeDocument.flatMap { items.document($0) }
        select(prefersFolderRow ? file ?? document : document)
    }

    // MARK: Activation

    @objc private func rowClicked() {
        click(row: outline.clickedRow, count: NSApp.currentEvent?.clickCount ?? 1)
    }

    func click(row: Int, count: Int = 1) {
        guard let item = outline.item(atRow: row) as? SidebarItem else { return }
        // A double-click is not a second click on a folder that just opened.
        if item.isDirectory, count > 1 { return }
        activate(item)
    }

    private func activateSelectedRow() {
        guard let item = selectedItem else { return }
        activate(item)
        switch item.kind {
        case .document, .file: actions.focusEditor()
        default: break
        }
    }

    private func activate(_ item: SidebarItem) {
        switch item.kind {
        case .document(let document):
            prefersFolderRow = false
            actions.showDocument(document.id)
        case .file(let url, _):
            prefersFolderRow = true
            actions.openFiles([url])
        case .directory:
            if outline.isItemExpanded(item) {
                outline.animator().collapseItem(item)
            } else {
                outline.animator().expandItem(item)
            }
        case .openFolder:
            actions.openFolder()
            selectActiveDocument()
        case .openFiles, .folder, .emptyFolder:
            break
        }
    }

    // MARK: Rows

    private func reconfigureVisibleRows() {
        outline.enumerateAvailableRowViews { rowView, row in
            guard let item = outline.item(atRow: row) as? SidebarItem else { return }
            configure(rowView.view(atColumn: 0) as? NSView, for: item)
        }
    }

    private func configure(_ view: NSView?, for item: SidebarItem) {
        if let cell = view as? SidebarRowView {
            cell.show(item, isActive: isActive(item)) { [weak self] in
                if case .document(let document) = item.kind { self?.actions.closeDocument(document.id) }
            }
        } else if let header = view as? SidebarHeaderView {
            header.title = item.title
        }
    }

    private func isActive(_ item: SidebarItem) -> Bool {
        switch item.kind {
        case .document(let document): document.id == content?.activeDocument
        case .file: activeFile === item
        default: false
        }
    }
}

extension SidebarListController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? SidebarItem)?.children.count ?? items.sections.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? SidebarItem)?.children[index] ?? items.sections[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let item = item as? SidebarItem else { return false }
        return item.isSection || item.isDirectory
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? SidebarItem)?.isSection == true
    }

    func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
        (item as? SidebarItem)?.isSection == false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
        (item as? SidebarItem)?.isSection == false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let item = item as? SidebarItem else { return false }
        return !item.isSection && item.kind != .emptyFolder
    }

    func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor column: NSTableColumn?, item: Any) -> String? {
        guard let item = item as? SidebarItem, !item.isSection else { return nil }
        return item.title
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        let view: NSView
        if item.isSection {
            view = item.kind == .openFiles
                ? SidebarHeaderView(symbol: "plus", label: L("New document")) { [weak self] _ in
                    self?.actions.newDocument()
                }
                : SidebarHeaderView(symbol: "ellipsis", label: L("Folder options")) { [weak self] button in
                    guard let self else { return }
                    folderMenu.menu(for: content?.folder?.url, actions: actions)
                        .popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
                }
        } else {
            let id = NSUserInterfaceItemIdentifier("row")
            view = outlineView.makeView(withIdentifier: id, owner: nil) ?? {
                let row = SidebarRowView()
                row.identifier = id
                return row
            }()
        }
        configure(view, for: item)
        return view
    }

    // MARK: Dragging

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        switch (item as? SidebarItem)?.kind {
        case .file(let url, _), .directory(let url, _): url as NSURL
        default: nil
        }
    }

    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?,
        proposedChildIndex index: Int
    ) -> NSDragOperation {
        let urls = Self.files(in: info.draggingPasteboard)
        guard !urls.isEmpty else { return [] }
        guard info.draggingSource as AnyObject? === outlineView else {
            // Files from elsewhere are opened where they are.
            outlineView.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return urls.contains(where: MarkdownFileDropResolver.isSupportedFileURL) ? .generic : []
        }
        guard let target = dropTarget(for: item as? SidebarItem), Self.canMove(urls, into: target.directory) else {
            return []
        }
        outlineView.setDropItem(target.item, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(
        _ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int
    ) -> Bool {
        let urls = Self.files(in: info.draggingPasteboard)
        guard info.draggingSource as AnyObject? === outlineView else {
            let files = urls.filter(MarkdownFileDropResolver.isSupportedFileURL)
            if !files.isEmpty { actions.openFiles(files) }
            return !files.isEmpty
        }
        guard let target = dropTarget(for: item as? SidebarItem), Self.canMove(urls, into: target.directory) else {
            return false
        }
        actions.move(urls, target.directory)
        return true
    }

    /// The folder that a drop on or between these rows means.
    private func dropTarget(for item: SidebarItem?) -> (item: SidebarItem, directory: URL)? {
        guard let folder = content?.folder, let section = items.sections.last else { return nil }
        var candidate = item
        while let current = candidate {
            if case .directory(let url, _) = current.kind { return (current, url) }
            if current === items.sections.first { return nil }
            candidate = outline.parent(forItem: current) as? SidebarItem
        }
        return (section, folder.url)
    }

    static func canMove(_ urls: [URL], into directory: URL) -> Bool {
        let target = directory.canonicalDocumentPath
        return urls.allSatisfy { target.path(below: $0) == nil && !target.isSameDocument(as: $0) }
            && urls.contains { $0.deletingLastPathComponent().canonicalDocumentPath != target }
    }

    private static func files(in pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}

extension SidebarListController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let item = outline.item(atRow: outline.clickedRow) as? SidebarItem else { return }
        menu.items = menuItems(for: item)
    }

    func menuItems(for item: SidebarItem) -> [NSMenuItem] {
        let actions = actions
        switch item.kind {
        case .document(let document):
            return [
                SidebarMenuItem(L("Open in New Window"), isEnabled: (content?.documents.count ?? 0) > 1) {
                    actions.openDocumentInNewWindow(document.id)
                },
                .separator()
            ] + fileItems(for: document.url) + [
                SidebarMenuItem(L("Close Tab")) { actions.closeDocument(document.id) }
            ]
        case .file(let url, _):
            return [
                SidebarMenuItem(L("Open")) { actions.openFiles([url]) },
                SidebarMenuItem(L("Open in New Window")) { actions.openFileInNewWindow(url) },
                .separator()
            ] + mutationItems(for: url)
        case .directory(let url, _):
            return newItems(in: url) + [.separator()] + mutationItems(for: url)
        case .folder:
            return content?.folder.map { newItems(in: $0.url) } ?? []
        case .openFiles, .openFolder, .emptyFolder:
            return []
        }
    }

    private func newItems(in directory: URL) -> [NSMenuItem] {
        let actions = actions
        return [
            SidebarMenuItem(L("New Markdown File")) { actions.newFile(directory) },
            SidebarMenuItem(L("New Folder")) { actions.newFolder(directory) }
        ]
    }

    private func fileItems(for url: URL?) -> [NSMenuItem] {
        guard let url else { return [] }
        let actions = actions
        return [
            SidebarMenuItem(L("Reveal in Finder")) { actions.revealInFinder(url) },
            SidebarMenuItem(L("Copy Path")) { actions.copyPath(url) },
            .separator()
        ]
    }

    private func mutationItems(for url: URL) -> [NSMenuItem] {
        let actions = actions
        return [
            SidebarMenuItem(L("Rename…")) { actions.rename(url) },
            SidebarMenuItem(L("Duplicate")) { actions.duplicate(url) }
        ] + fileItems(for: url) + [
            SidebarMenuItem(L("Move to Trash")) { actions.moveToTrash(url) }
        ]
    }
}
