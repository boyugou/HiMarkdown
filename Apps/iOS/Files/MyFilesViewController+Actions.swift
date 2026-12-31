import PlatformKit
import UIKit

extension MyFilesViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if isSelecting {
            selectionDidChange()
            return
        }
        guard let item = item(at: indexPath) else { return }
        if item.isDirectory { collectionView.deselectItem(at: indexPath, animated: true) }
        open(item)
    }

    private func open(_ item: MyFilesItem) {
        if let location = item.outside {
            openLocation(location)
        } else if item.isDirectory {
            let child = MyFilesViewController(directory: item.url, isRoot: false, locations: locations)
            navigationController?.pushViewController(child, animated: true)
        } else {
            openListedDocument(item.url)
        }
    }

    /// Outside places stay where they are, so they take no part in moving and deleting.
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        !isSelecting || item(at: indexPath)?.outside == nil
    }

    func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if isSelecting { selectionDidChange() }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isSelecting, let item = item(at: indexPath) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            if let location = item.outside {
                return outsideMenu(for: item, location: location, from: collectionView.cellForItem(at: indexPath))
            }
            let open = UIAction(
                title: NSLocalizedString("Open", comment: ""),
                image: UIImage(
                    systemName: item.isDirectory
                        ? "folder"
                        : "doc.text"
                )
            ) { _ in self.open(item) }
            let rename = UIAction(
                title: NSLocalizedString("Rename", comment: ""),
                image: UIImage(systemName: "pencil")
            ) { _ in self.promptRename(item) }
            let move = UIAction(
                title: NSLocalizedString("Move to…", comment: ""),
                image: UIImage(systemName: "folder")
            ) { _ in self.promptMove(item) }
            let duplicate = UIAction(
                title: NSLocalizedString("Duplicate", comment: ""),
                image: UIImage(systemName: "plus.square.on.square")
            ) { _ in self.duplicate(item) }
            let share = UIAction(
                title: NSLocalizedString("Share", comment: ""),
                image: UIImage(systemName: "square.and.arrow.up")
            ) { _ in self.share(item, from: collectionView.cellForItem(at: indexPath)) }
            let delete = UIAction(
                title: NSLocalizedString("Delete", comment: ""),
                image: UIImage(systemName: "trash"),
                attributes: .destructive
            ) { _ in self.delete([item]) }
            return UIMenu(children: [open] + newWindowActions(for: item) + [
                rename,
                move,
                duplicate,
                share,
                UIMenu(options: .displayInline, children: [delete])
            ])
        }
    }

    // MARK: - Open

    func openEditor(for url: URL, matching query: String? = nil, newNote: NewNote? = nil) {
        // Mark the row open in the sidebar (tap, create, import, and open-in all
        // route through here).
        selectedURL = url
        // Opening a shared-in document clears its "just arrived" dot.
        clearArrivedMarker(for: url)
        // The split coordinator owns the editor column and the open-document
        // lifecycle (flush/close on swap); route every open through it.
        if let split = workspace {
            split.openDocument(url, revealing: query.map(DocumentReveal.searchResult), newNote: newNote)
            return
        }
        // Defensive fallback when not hosted in the split coordinator: present
        // the editor modally inside its own navigation controller.
        let document = MarkdownUIDocument(fileURL: url)
        let editor = EditorViewController(document: document)
        editor.reveal(query.map(DocumentReveal.searchResult))
        let nav = UINavigationController(rootViewController: editor)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    /// The system names this action and leaves it out where there is only one window.
    func newWindowActions(for item: MyFilesItem) -> [UIMenuElement] {
        guard !item.isDirectory, UIApplication.shared.supportsMultipleScenes,
              let activity = SceneDelegate.activity(for: item.url, in: locations) else { return [] }
        return [UIWindowScene.ActivationAction { _ in UIWindowScene.ActivationConfiguration(userActivity: activity) }]
    }

    // MARK: - Create

    func createDocument() {
        let directory = directory
        changeFiles({
            try MyFilesStore().createDocument(named: NSLocalizedString("Untitled", comment: ""), in: directory)
        }, then: { self.openEditor(for: $0, newNote: NewNote()) })
    }

    /// Adds files away from the main thread. A sync service may keep the caller waiting,
    /// and an open document that is read for a copy first has to write its text, for which
    /// it needs the main thread.
    func changeFiles<Value: Sendable>(
        _ work: @escaping @Sendable () throws -> Value, then finish: @escaping (Value) -> Void = { _ in }
    ) {
        Task {
            do {
                let value = try await Task.detached(priority: .userInitiated, operation: work).value
                reload(animated: true)
                Haptics.created()
                finish(value)
            } catch { presentError(error) }
        }
    }

    func promptNewFolder() {
        promptForName(
            title: NSLocalizedString("New Folder", comment: ""),
            initial: "",
            placeholder: NSLocalizedString("Folder Name", comment: "")
        ) { [weak self] name in
            guard let self else { return }
            let directory = directory
            changeFiles { try MyFilesStore().createFolder(named: name, in: directory) }
        }
    }

    /// Changes files away from the main thread, because a sync service may keep the
    /// caller waiting. An open document among them is saved and closed first, and opens
    /// again at its `destination`; with none it stays closed.
    func changeFiles<Value: Sendable>(
        _ items: [MyFilesItem],
        by work: @escaping @Sendable (MyFilesItem) throws -> Value,
        destination: @escaping (Value) -> URL?,
        then finish: @escaping ([(item: MyFilesItem, result: Result<Value, Error>)]) -> Void
    ) {
        let change: (@escaping ([(item: MyFilesItem, destination: URL?)]) -> Void) -> Void = { complete in
            Task {
                let results = await Task.detached(priority: .userInitiated) {
                    items.map { item in (item: item, result: Result { try work(item) }) }
                }.value
                self.reload(animated: true)
                complete(results.map { item, result in
                    switch result {
                    case .success(let value): (item, destination(value))
                    case .failure: (item, item.url)
                    }
                })
                finish(results)
            }
        }
        if let split = workspace {
            split.changeFiles(items, perform: change)
        } else {
            change { _ in }
        }
    }

    func promptRename(_ item: MyFilesItem) {
        promptForName(
            title: NSLocalizedString("Rename", comment: ""),
            initial: item.displayName,
            placeholder: ""
        ) { [weak self] name in self?.rename(item, to: name) }
    }

    func rename(_ item: MyFilesItem, to name: String) {
        changeFiles([item], by: { try MyFilesStore().rename($0, to: name) }, destination: { $0 }) { [weak self] in
            if case .failure(let error)? = $0.first?.result { self?.presentError(error) }
        }
    }

    func promptMove(_ item: MyFilesItem) {
        promptMove([item])
    }

    func promptMove(_ items: [MyFilesItem]) {
        guard !items.isEmpty, !isMovingItems else { return }
        // A search result can be in one of the added folders. It is moved inside that folder.
        let folders = Set(items.map { item in locations.location(containing: item.url).flatMap { $0.isFolder
                ? $0.url
                : nil
        } })
        let picker = MoveDestinationPicker(
            items: items,
            directory: folders.count == 1 ? folders.first.flatMap { $0 } ?? place.url : place.url,
            store: store
        ) { [weak self] destination in
            self?.moveItems(items, into: destination)
        }
        let nav = UINavigationController(rootViewController: picker)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    func moveItems(_ items: [MyFilesItem], into destination: URL) {
        guard !items.isEmpty, !isMovingItems else { return }
        isMovingItems = true
        updateSelectionItems()
        let finish = {
            self.isMovingItems = false
            self.updateSelectionItems()
        }
        let change: (@escaping ([(item: MyFilesItem, destination: URL?)]) -> Void) -> Void = { complete in
            Task {
                do {
                    let moved = try await MyFilesStore.moveInBackground(
                        items, into: destination, outsideFolders: self.locations.folders.map(\.url)
                    )
                    if !moved.places.isEmpty {
                        self.endSelecting()
                        Haptics.success()
                    }
                    self.reload(animated: true)
                    finish()
                    complete(items.compactMap { item in moved.places[item.url].map { (item, $0) } })
                    self.workspace?.movedNotes.report(moved.unread)
                } catch {
                    self.reload(animated: true)
                    self.presentError(error)
                    finish()
                    complete([])
                }
            }
        }
        if let split = workspace {
            split.changeFiles(items, onCloseFailure: finish, after: {
                await MyFilesStore.getFromCloud(
                    items, into: destination, outsideFolders: self.locations.folders.map(\.url)
                )
            }, perform: change)
        } else {
            change { _ in }
        }
    }

    func duplicate(_ item: MyFilesItem) {
        changeFiles { try MyFilesStore().duplicate(item) }
    }

    func share(_ item: MyFilesItem, from sourceView: UIView?) {
        let bytes = item.isDirectory ? nil : try? Data(regularFileAt: item.url)
        let source = bytes.flatMap(MarkdownFileEncoding.decode)?.text
        let items = source.flatMap { try? DocumentSharePackage.items(for: item.url, source: $0) } ?? [item.url]
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = sourceView ?? view
        activity.popoverPresentationController?.sourceRect = (sourceView ?? view).bounds
        present(activity, animated: true)
    }

    // MARK: - Helpers

    private func promptForName(
        title: String,
        initial: String,
        placeholder: String,
        commit: @escaping (String) -> Void
    ) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = initial
            tf.placeholder = placeholder
            tf.clearButtonMode = .whileEditing
            tf.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert
            .addAction(UIAlertAction(title: NSLocalizedString("Done", comment: ""), style: .default) { [weak alert] _ in
                commit(alert?.textFields?.first?.text ?? "")
            })
        present(alert, animated: true)
    }

    func presentError(_ error: Error) {
        let alert = UIAlertController(
            title: NSLocalizedString("Something went wrong", comment: ""),
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}
