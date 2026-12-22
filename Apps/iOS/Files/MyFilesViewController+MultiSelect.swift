import UIKit

enum MyFilesBatchError: LocalizedError {
    case someItemsNotDeleted

    var errorDescription: String? {
        switch self {
        case .someItemsNotDeleted:
            return NSLocalizedString("Some items could not be deleted.", comment: "")
        }
    }
}

/// Multi-select batch operations: rename/move/duplicate/delete were strictly
/// single-item until now. A Select button (top-left) enters an editing mode where tapping a row
/// toggles its checkmark instead of opening it, and a bottom toolbar offers
/// Move/Delete for the whole selection — mirroring the system Files app's own
/// batch-selection idiom, adapted to this app's sidebar-list appearance.
extension MyFilesViewController {
    var isSelecting: Bool { collectionView?.isEditing ?? false }

    /// The toolbar while browsing. It shows symbols only: a long word for
    /// "Select" makes the system move Add into an overflow menu.
    func showBrowsingItems() {
        let select = UIBarButtonItem(
            image: UIImage(systemName: "checkmark.circle"),
            primaryAction: UIAction { [weak self] _ in self?.beginSelecting() }
        )
        select.accessibilityLabel = NSLocalizedString("Select", comment: "")
        let sort = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), menu: makeSortMenu())
        sort.accessibilityLabel = NSLocalizedString("Sort By", comment: "")
        navigationItem.leftBarButtonItem = select
        navigationItem.rightBarButtonItems = [UIBarButtonItem(systemItem: .add, menu: makeAddMenu()), sort]
    }

    func beginSelecting() {
        guard !isSelecting else { return }
        collectionView.isEditing = true
        collectionView.allowsMultipleSelectionDuringEditing = true
        // Cancel is the way out while choosing files.
        navigationItem.hidesBackButton = true
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: NSLocalizedString("Cancel", comment: ""),
            primaryAction: UIAction { [weak self] _ in self?.endSelecting() }
        )
        navigationItem.rightBarButtonItems = nil
        showSelectionToolbar()
        updateSelectionToolbarState()
    }

    func endSelecting() {
        guard isSelecting else { return }
        collectionView.indexPathsForSelectedItems?.forEach { collectionView.deselectItem(at: $0, animated: false) }
        collectionView.isEditing = false
        navigationItem.hidesBackButton = false
        showBrowsingItems()
        hideSelectionToolbar()
    }

    /// Every currently-checked row, in list order (not selection order) — a
    /// batch delete/move should act top-to-bottom regardless of tap sequence.
    var selectedItems: [MyFilesItem] {
        guard let indexPaths = collectionView.indexPathsForSelectedItems else { return [] }
        return indexPaths.sorted { $0.item < $1.item }.compactMap { item(at: $0) }
    }

    /// Called from `collectionView(_:didSelectItemAt:)`/`didDeselectItemAt:`
    /// while selecting, instead of opening the row.
    func selectionDidChange() {
        updateSelectionToolbarState()
        announceSelectionCount()
    }

    private func announceSelectionCount() {
        let count = selectedItems.count
        let message = count == 0
            ? NSLocalizedString("No items selected", comment: "")
            : String(format: NSLocalizedString("%d items selected", comment: ""), count)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func showSelectionToolbar() {
        guard selectionToolbar == nil else { return }
        let toolbar = UIToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)
        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        selectionToolbar = toolbar
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        toolbar.alpha = reduceMotion ? 1 : 0
        if !reduceMotion {
            UIView.animate(withDuration: 0.2) { toolbar.alpha = 1 }
        }
    }

    private func hideSelectionToolbar() {
        guard let toolbar = selectionToolbar else { return }
        selectionToolbar = nil
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let remove = { toolbar.removeFromSuperview() }
        guard !reduceMotion else { remove(); return }
        UIView.animate(withDuration: 0.2, animations: { toolbar.alpha = 0 }, completion: { _ in remove() })
    }

    func updateSelectionToolbarState() {
        guard let toolbar = selectionToolbar else { return }
        let hasSelection = !selectedItems.isEmpty && !isMovingItems
        let moveButton = UIBarButtonItem(
            title: NSLocalizedString("Move", comment: ""),
            primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                self.promptMove(self.selectedItems)
            }
        )
        moveButton.isEnabled = hasSelection
        let deleteButton = UIBarButtonItem(
            title: NSLocalizedString("Delete", comment: ""),
            primaryAction: UIAction { [weak self] _ in
                guard let self, !self.isMovingItems else { return }
                self.confirmBatchDelete(self.selectedItems)
            }
        )
        deleteButton.tintColor = .systemRed
        deleteButton.isEnabled = hasSelection
        toolbar.items = [moveButton, .flexibleSpace(), deleteButton]
    }

    private func confirmBatchDelete(_ items: [MyFilesItem]) {
        guard !items.isEmpty else { return }
        let message = items.count == 1
            ? (items[0].isDirectory
                ? NSLocalizedString("Delete this folder and everything in it?", comment: "")
                : NSLocalizedString("Delete this document?", comment: ""))
            : String(format: NSLocalizedString("Delete %d items?", comment: ""), items.count)
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert
            .addAction(
                UIAlertAction(
                    title: NSLocalizedString("Delete", comment: ""),
                    style: .destructive
                ) { [weak self] _ in
                    self?.performBatchDelete(items)
                }
            )
        if let popover = alert.popoverPresentationController {
            popover.barButtonItem = selectionToolbar?.items?.last
        }
        present(alert, animated: true)
    }

    private func performBatchDelete(_ items: [MyFilesItem]) {
        var staged: [(original: URL, staged: URL)] = []
        var failed = false
        let group = DispatchGroup()
        for item in items {
            group.enter()
            changeFile(item, onCloseFailure: {
                failed = true
                group.leave()
            }) {
                defer { group.leave() }
                do {
                    let stagedURL = try self.store.stageForDeletion(item)
                    staged.append((item.url, stagedURL))
                    return nil
                } catch {
                    failed = true
                    return item.url
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.endSelecting()
            self.reload(animated: true)
            Haptics.warning()
            guard !staged.isEmpty else { return }
            if failed {
                self.presentError(MyFilesBatchError.someItemsNotDeleted)
            }
            let message = staged.count == 1
                ? String(
                    format: NSLocalizedString("Deleted \u{201C}%@\u{201D}", comment: ""),
                    items.first { $0.url == staged[0].original }?.displayName ?? ""
                )
                : String(format: NSLocalizedString("Deleted %d items", comment: ""), staged.count)
            UndoToast.present(
                in: self.view,
                message: message,
                accent: UIColor(named: "AccentColor") ?? self.view.tintColor,
                onUndo: { [weak self] in
                    guard let self else { return }
                    for entry in staged { try? self.store.restoreFromStaging(entry.staged, to: entry.original) }
                    self.reload(animated: true)
                },
                onExpire: { [weak self] in
                    for entry in staged { self?.store.purgeStaged(entry.staged) }
                }
            )
        }
    }
}
