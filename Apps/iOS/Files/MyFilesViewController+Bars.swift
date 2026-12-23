import UIKit

/// The bars of the list. Writing a new note is one tap, beside the search field where
/// the thumb is on an iPhone and at the top of the sidebar on an iPad. Everything
/// else is in one menu.
extension MyFilesViewController {
    private var hasBottomBar: Bool { traitCollection.userInterfaceIdiom == .phone }

    func showBrowsingItems() {
        let compose = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            primaryAction: UIAction { [weak self] _ in self?.createDocument() }
        )
        compose.accessibilityLabel = NSLocalizedString("New Document", comment: "")
        compose.accessibilityIdentifier = "files.compose"
        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: makeMoreMenu())
        more.accessibilityLabel = NSLocalizedString("More", comment: "The menu of the file list")
        more.accessibilityIdentifier = "files.more"

        navigationItem.leftBarButtonItem = nil
        navigationItem.hidesBackButton = false
        navigationItem.title = title
        if hasBottomBar {
            navigationItem.rightBarButtonItems = [more]
            if #available(iOS 26, *) {
                toolbarItems = [navigationItem.searchBarPlacementBarButtonItem, .flexibleSpace(), compose]
            } else {
                toolbarItems = [.flexibleSpace(), compose]
            }
        } else {
            navigationItem.rightBarButtonItems = [more, compose]
            toolbarItems = nil
        }
        updateBottomBar()
    }

    /// The bar belongs to the list. The editor uses the whole height.
    func updateBottomBar(isLeaving: Bool = false) {
        navigationController?.setToolbarHidden(isLeaving || toolbarItems == nil, animated: view.window != nil)
    }

    /// Built each time it opens, so it always shows the present order.
    private func makeMoreMenu() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] complete in
            complete(self?.moreMenuElements() ?? [])
        }])
    }

    func moreMenuElements() -> [UIMenuElement] {
        func action(_ title: String, _ symbol: String, _ run: @escaping (MyFilesViewController) -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in
                if let self { run(self) }
            }
        }
        func group(_ elements: [UIMenuElement]) -> UIMenu { UIMenu(options: .displayInline, children: elements) }

        let select = action(NSLocalizedString("Select", comment: ""), "checkmark.circle") { $0.beginSelecting() }
        select.attributes = dataSource.snapshot().itemIdentifiers.contains { $0.outside == nil } ? [] : .disabled
        var places = [
            action(NSLocalizedString("New Folder", comment: ""), "folder.badge.plus") { $0.promptNewFolder() },
            action(NSLocalizedString("Open from Files…", comment: ""), "doc") { $0.openFromFiles() }
        ]
        if isRoot {
            places.append(action(
                NSLocalizedString("Add Folder…", comment: "Show an outside folder in the list"), "folder"
            ) { $0.addFolderFromFiles() })
        }
        let sorting = UIMenu(
            title: NSLocalizedString("Sort By", comment: ""), subtitle: sort.title,
            image: UIImage(systemName: "arrow.up.arrow.down"), children: makeSortMenu().children
        )
        let settings = action(NSLocalizedString("Settings…", comment: ""), "gearshape") { list in
            list.workspace?.presentSettings()
        }
        return [group([select]), group(places), group([sorting])] + (isRoot ? [group([settings])] : [])
    }
}
