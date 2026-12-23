import UIKit

/// Operations on several items. Selecting shows a check circle in each row, the count as
/// the title, and Move and Delete in place of the search field.
extension MyFilesViewController {
    var isSelecting: Bool { collectionView?.isEditing ?? false }

    func beginSelecting() {
        guard !isSelecting else { return }
        collectionView.isEditing = true
        collectionView.allowsMultipleSelectionDuringEditing = true
        // The person can select among search results, so only an idle search leaves.
        if navigationItem.searchController?.isActive == false {
            hiddenSearch = navigationItem.searchController
            navigationItem.searchController = nil
        }
        // Done is the way out while choosing files.
        navigationItem.hidesBackButton = true
        updateSelectionItems()
    }

    func endSelecting() {
        guard isSelecting else { return }
        collectionView.indexPathsForSelectedItems?.forEach { collectionView.deselectItem(at: $0, animated: false) }
        collectionView.isEditing = false
        if let hiddenSearch { navigationItem.searchController = hiddenSearch }
        hiddenSearch = nil
        showBrowsingItems()
    }

    /// Every checked row, in list order and not in the order of the taps.
    var selectedItems: [MyFilesItem] {
        guard let indexPaths = collectionView.indexPathsForSelectedItems else { return [] }
        return indexPaths.sorted().compactMap { item(at: $0) }
    }

    /// Called instead of opening the row while selecting.
    func selectionDidChange() {
        updateSelectionItems()
        UIAccessibility.post(notification: .announcement, argument: selectionTitle)
    }

    private var selectionTitle: String {
        let count = selectedItems.count
        return count == 0
            ? NSLocalizedString("Select Items", comment: "Title while choosing files")
            : String(format: NSLocalizedString("%d Selected", comment: "Number of chosen files"), count)
    }

    private var selectablePaths: [IndexPath] {
        dataSource.snapshot().itemIdentifiers.filter { $0.outside == nil }.compactMap { dataSource.indexPath(for: $0) }
    }

    private func toggleAll() {
        if selectedItems.count == selectablePaths.count {
            selectablePaths.forEach { collectionView.deselectItem(at: $0, animated: false) }
        } else {
            selectablePaths.forEach { collectionView.selectItem(at: $0, animated: false, scrollPosition: []) }
        }
        selectionDidChange()
    }

    func updateSelectionItems() {
        guard isSelecting else { return }
        navigationItem.title = selectionTitle
        let areAllSelected = !selectablePaths.isEmpty && selectedItems.count == selectablePaths.count
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: areAllSelected
                ? NSLocalizedString("Deselect All", comment: "")
                : NSLocalizedString("Select All", comment: ""),
            primaryAction: UIAction { [weak self] _ in self?.toggleAll() }
        )
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.endSelecting() })
        done.accessibilityIdentifier = "files.doneSelecting"
        navigationItem.rightBarButtonItems = [done]

        let canChange = !selectedItems.isEmpty && !isMovingItems
        let move = UIBarButtonItem(
            image: UIImage(systemName: "folder"),
            primaryAction: UIAction { [weak self] _ in self.map { $0.promptMove($0.selectedItems) } }
        )
        move.accessibilityLabel = NSLocalizedString("Move", comment: "")
        move.isEnabled = canChange
        let delete = UIBarButtonItem(
            image: UIImage(systemName: "trash"),
            primaryAction: UIAction { [weak self] _ in self.map { $0.delete($0.selectedItems) } }
        )
        delete.accessibilityLabel = NSLocalizedString("Delete", comment: "")
        delete.tintColor = .systemRed
        delete.isEnabled = canChange
        // The bar of an iPad sidebar has no room for a title between its buttons.
        let count = UILabel()
        count.text = selectionTitle
        count.font = .preferredFont(forTextStyle: .headline)
        toolbarItems = hasBottomBar
            ? [move, .flexibleSpace(), delete]
            : [move, .flexibleSpace(), UIBarButtonItem(customView: count), .flexibleSpace(), delete]
        updateBottomBar()
    }
}
