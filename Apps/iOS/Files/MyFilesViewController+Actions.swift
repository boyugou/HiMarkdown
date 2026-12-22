import UIKit
import UniformTypeIdentifiers

extension MyFilesViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if isSelecting {
            selectionDidChange()
            return
        }
        guard let item = item(at: indexPath) else { return }
        if item.isDirectory {
            collectionView.deselectItem(at: indexPath, animated: true)
            let child = MyFilesViewController(directory: item.url, isRoot: false)
            navigationController?.pushViewController(child, animated: true)
        } else {
            openListedDocument(item.url)
        }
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
            let open = UIAction(
                title: NSLocalizedString("Open", comment: ""),
                image: UIImage(
                    systemName: item.isDirectory
                        ? "folder"
                        : "doc.text"
                )
            ) { _ in
                if item.isDirectory {
                    self.navigationController?.pushViewController(
                        MyFilesViewController(directory: item.url, isRoot: false),
                        animated: true
                    )
                } else { self.openListedDocument(item.url) }
            }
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
            ) { _ in self.confirmDelete(item) }
            return UIMenu(children: [
                open,
                rename,
                move,
                duplicate,
                share,
                UIMenu(options: .displayInline, children: [delete])
            ])
        }
    }

    // MARK: - Open

    func openEditor(for url: URL, matching query: String? = nil) {
        // Mark the row open in the sidebar (tap, create, import, and open-in all
        // route through here).
        selectedURL = url
        // Opening a shared-in document clears its "just arrived" dot.
        clearArrivedMarker(for: url)
        // The split coordinator owns the editor column and the open-document
        // lifecycle (flush/close on swap); route every open through it.
        if let split = splitViewController as? WorkspaceSplitViewController {
            split.openDocument(url, revealing: query.map(DocumentReveal.searchResult))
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

    // MARK: - Create

    func createDocument() {
        do {
            let url = try store.createDocument(named: NSLocalizedString("Untitled", comment: ""), in: directory)
            reload(animated: true)
            Haptics.created()
            openEditor(for: url)
        } catch { presentError(error) }
    }

    func promptNewFolder() {
        promptForName(
            title: NSLocalizedString("New Folder", comment: ""),
            initial: "",
            placeholder: NSLocalizedString("Folder Name", comment: "")
        ) { [weak self] name in
            guard let self else { return }
            do {
                _ = try self.store.createFolder(named: name, in: self.directory); self.reload(animated: true); Haptics
                    .created()
            } catch { self.presentError(error) }
        }
    }

    func changeFile(
        _ item: MyFilesItem,
        onCloseFailure: @escaping () -> Void = {},
        perform change: @escaping () -> URL?
    ) {
        if let split = splitViewController as? WorkspaceSplitViewController {
            split.changeFile(item, onCloseFailure: onCloseFailure, perform: change)
        } else {
            _ = change()
        }
    }

    func promptRename(_ item: MyFilesItem) {
        promptForName(
            title: NSLocalizedString("Rename", comment: ""),
            initial: item.displayName,
            placeholder: ""
        ) { [weak self] name in
            guard let self else { return }
            self.changeFile(item) {
                do {
                    let newURL = try self.store.rename(item, to: name)
                    self.reload(animated: true)
                    return newURL
                } catch {
                    self.presentError(error)
                    return item.url
                }
            }
        }
    }

    func promptMove(_ item: MyFilesItem) {
        promptMove([item])
    }

    func promptMove(_ items: [MyFilesItem]) {
        guard !items.isEmpty, !isMovingItems else { return }
        let picker = MoveDestinationPicker(
            items: items,
            directory: MyFilesStore.documentsRoot,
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
        updateSelectionToolbarState()
        let finish = {
            self.isMovingItems = false
            self.updateSelectionToolbarState()
        }
        let change: (@escaping ([(item: MyFilesItem, destination: URL?)]) -> Void) -> Void = { complete in
            Task {
                do {
                    let locations = try await MyFilesStore.moveInBackground(items, into: destination)
                    if !locations.isEmpty {
                        self.endSelecting()
                        Haptics.success()
                    }
                    self.reload(animated: true)
                    finish()
                    complete(items.compactMap { item in locations[item.url].map { (item, $0) } })
                } catch {
                    self.reload(animated: true)
                    self.presentError(error)
                    finish()
                    complete([])
                }
            }
        }
        if let split = splitViewController as? WorkspaceSplitViewController {
            split.changeFiles(items, onCloseFailure: finish, perform: change)
        } else {
            change { _ in }
        }
    }

    func duplicate(_ item: MyFilesItem) {
        let ext = item.isDirectory ? nil : item.url.pathExtension
        let base = item.isDirectory ? item.url.lastPathComponent : item.url.deletingPathExtension().lastPathComponent
        let target = store.uniqueURL(forBaseName: base, extension: ext, in: directory)
        do { try store.fileManager.copyItem(at: item.url, to: target); reload(animated: true); Haptics.created() }
        catch { presentError(error) }
    }

    func confirmDelete(_ item: MyFilesItem) {
        let message = item.isDirectory
            ? NSLocalizedString("Delete this folder and everything in it?", comment: "")
            : NSLocalizedString("Delete this document?", comment: "")
        let alert = UIAlertController(title: item.displayName, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert
            .addAction(
                UIAlertAction(
                    title: NSLocalizedString("Delete", comment: ""),
                    style: .destructive
                ) { [weak self] _ in
                    guard let self else { return }
                    self.changeFile(item) {
                        do {
                            // Stage rather than remove, so the delete can be undone.
                            let staged = try self.store.stageForDeletion(item)
                            self.reload(animated: true)
                            Haptics.warning()
                            UndoToast.present(
                                in: self.view,
                                message: String(
                                    format: NSLocalizedString("Deleted \u{201C}%@\u{201D}", comment: ""),
                                    item.displayName
                                ),
                                accent: UIColor(named: "AccentColor") ?? self.view.tintColor,
                                onUndo: { [weak self] in
                                    guard let self else { return }
                                    try? self.store.restoreFromStaging(staged, to: item.url)
                                    self.reload(animated: true)
                                },
                                onExpire: { [weak self] in self?.store.purgeStaged(staged) }
                            )
                            return nil
                        } catch {
                            self.presentError(error)
                            return item.url
                        }
                    }
                }
            )
        present(alert, animated: true)
    }

    func share(_ item: MyFilesItem, from sourceView: UIView?) {
        let source = item.isDirectory ? nil : try? String(contentsOf: item.url, encoding: .utf8)
        let items = source.flatMap { try? DocumentSharePackage.items(for: item.url, source: $0) } ?? [item.url]
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = sourceView ?? view
        activity.popoverPresentationController?.sourceRect = (sourceView ?? view).bounds
        present(activity, animated: true)
    }

    /// Opens a document arriving from outside the browser (Open-in / Handoff /
    /// shared `.md`). A file already inside the local store opens in place; an
    /// external one is copied into the store first, so it lands in My Files.
    func openExternalURL(_ url: URL) {
        let docsPath = MyFilesStore.documentsRoot.standardizedFileURL.path
        if url.standardizedFileURL.path.hasPrefix(docsPath) {
            openEditor(for: url)
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let base = url.deletingPathExtension().lastPathComponent
        let target = store.uniqueURL(forBaseName: base, extension: "md", in: MyFilesStore.documentsRoot)
        do {
            try store.fileManager.copyItem(at: url, to: target)
            reload(animated: true)
            openEditor(for: target)
        } catch {
            // Don't fall back to opening the external URL: the security scope is
            // released on return (the defer above), so the editor's later
            // coordinated read would fail. Surface the copy error instead.
            presentError(error)
        }
    }

    // MARK: - Import from the Files app (iCloud Drive / external providers)

    func importFromFiles() {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [UTType("net.daringfireball.markdown") ?? .plainText, .plainText, .text],
            asCopy: true
        )
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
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

extension MyFilesViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var firstImported: URL?
        for url in urls {
            do {
                // asCopy gives a temp copy; move it into the local store.
                let target = try store.importFile(at: url, into: directory, move: true)
                if firstImported == nil { firstImported = target }
            } catch { presentError(error); return }
        }
        reload(animated: true)
        if urls.count == 1, let imported = firstImported { openEditor(for: imported) }
    }
}
