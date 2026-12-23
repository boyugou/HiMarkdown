import PlatformKit
import UIKit
import UniformTypeIdentifiers

/// Documents and folders that live elsewhere, such as in iCloud Drive. They are
/// edited where they are; the list at the root only points to them.
extension MyFilesViewController {
    static var ownFolderTitle: String {
        UIDevice.current.userInterfaceIdiom == .pad
            ? NSLocalizedString("On My iPad", comment: "The app's own folder, as in the Files app")
            : NSLocalizedString("On My iPhone", comment: "The app's own folder, as in the Files app")
    }

    /// The rows for the outside places, folders first. Only the root shows them.
    var outsideItems: [MyFilesItem] {
        guard isRoot else { return [] }
        return (locations.folders + locations.files).map {
            MyFilesItem(url: $0.url, isDirectory: $0.isFolder, modifiedDate: .distantPast, size: 0, outside: $0)
        }
    }

    // MARK: - Choosing

    func openFromFiles() {
        presentPicker(for: [UTType("net.daringfireball.markdown") ?? .plainText, .plainText, .text])
    }

    func addFolderFromFiles() {
        presentPicker(for: [.folder])
    }

    private func presentPicker(for types: [UTType]) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
        picker.allowsMultipleSelection = types != [.folder]
        picker.delegate = self
        present(picker, animated: true)
    }

    // MARK: - Opening

    /// Opens a document arriving from outside the browser: from the Files app, another
    /// app, or Handoff. It is edited where it is. A copy made for this app
    /// (`inPlace` is false), or a file whose place cannot be kept, joins My Files.
    func openExternalURL(_ url: URL, inPlace: Bool = true) {
        if url.path(inside: MyFilesStore.documentsRoot) != nil {
            openEditor(for: url)
            return
        }
        if inPlace, let folder = locations.location(containing: url), folder.isFolder {
            openLocation(folder, thenShow: url)
            return
        }
        if inPlace, let location = try? locations.add(url) {
            openEditor(for: location.url)
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let target = try store.importFile(at: url, into: MyFilesStore.documentsRoot, move: false)
            reload(animated: true)
            openEditor(for: target)
        } catch {
            presentError(error)
        }
    }

    /// Opens an outside place: a document in the editor, a folder as the next list, or
    /// `document` inside the folder.
    func openLocation(_ location: OutsideLocation, thenShow document: URL? = nil) {
        let request = workspace?.beginOpening()
        Task {
            do {
                let url = try await locations.url(of: location)
                // The person went on to something else while a slow service was looking.
                guard workspace?.isLatestOpening(request) ?? true else { return }
                if let document {
                    openEditor(for: document)
                } else if location.isFolder {
                    navigationController?.pushViewController(
                        MyFilesViewController(directory: url, isRoot: false, locations: locations), animated: true
                    )
                } else {
                    openEditor(for: url)
                }
            } catch {
                presentUnavailable(location)
            }
        }
    }

    private func presentUnavailable(_ location: OutsideLocation) {
        let alert = UIAlertController(
            title: String(
                format: NSLocalizedString("\u{201C}%@\u{201D} can't be opened", comment: "A file or folder"),
                location.url.lastPathComponent
            ),
            message: NSLocalizedString(
                "It may have been moved or deleted, or the app that stores it may be signed out.", comment: ""
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(
            title: NSLocalizedString("Remove from List", comment: ""), style: .destructive
        ) { [weak self] _ in self?.locations.remove(location) })
        present(alert, animated: true)
    }

    // MARK: - Row actions

    /// The file stays where it is, so the actions are about the list and about copies.
    func outsideMenu(for item: MyFilesItem, location: OutsideLocation, from cell: UIView?) -> UIMenu {
        var actions: [UIMenuElement] = [
            UIAction(
                title: NSLocalizedString("Open", comment: ""),
                image: UIImage(systemName: location.isFolder ? "folder" : "doc.text")
            ) { [weak self] _ in self?.openLocation(location) }
        ]
        if !location.isFolder {
            actions += newWindowActions(for: item)
            actions.append(UIAction(
                title: NSLocalizedString("Copy to My Files", comment: ""),
                image: UIImage(systemName: "plus.square.on.square")
            ) { [weak self] _ in self?.copyToMyFiles(location) })
            actions.append(UIAction(
                title: NSLocalizedString("Share", comment: ""), image: UIImage(systemName: "square.and.arrow.up")
            ) { [weak self] _ in
                Task {
                    guard let self, let url = try? await self.locations.url(of: location) else { return }
                    self.share(MyFilesItem(url: url, isDirectory: false, modifiedDate: .now, size: 0), from: cell)
                }
            })
        }
        let remove = UIAction(
            title: NSLocalizedString("Remove from List", comment: ""), image: UIImage(systemName: "minus.circle")
        ) { [weak self] _ in self?.locations.remove(location) }
        return UIMenu(children: actions + [UIMenu(options: .displayInline, children: [remove])])
    }

    private func copyToMyFiles(_ location: OutsideLocation) {
        Task {
            do {
                let url = try await locations.url(of: location), root = MyFilesStore.documentsRoot
                changeFiles { try MyFilesStore().importFile(at: url, into: root, move: false) }
            } catch { presentUnavailable(location) }
        }
    }
}

extension MyFilesViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        do {
            // The first one is opened, so it is also the first in the list.
            for url in urls.dropFirst().reversed() where url.path(inside: MyFilesStore.documentsRoot) == nil {
                try locations.add(url)
            }
            guard let first = urls.first else { return }
            if first.hasDirectoryPath {
                openLocation(try locations.add(first))
            } else {
                openExternalURL(first)
            }
        } catch { presentError(error) }
    }
}

extension URL {
    /// Where an outside file or folder is, in the words of the Files app: "iCloud
    /// Drive › Notes". Other services keep their files in places whose names mean
    /// nothing to people, so only the folder is named there.
    @MainActor
    var placeDescription: String {
        let parents = Array(standardizedFileURL.deletingLastPathComponent().pathComponents)
        guard let drive = parents.firstIndex(of: "Mobile Documents"), drive + 1 < parents.count else {
            let folder = parents.last ?? ""
            return folder == "File Provider Storage" ? MyFilesViewController.ownFolderTitle : folder
        }
        let isDrive = parents[drive + 1] == "com~apple~CloudDocs"
        let inside = parents.dropFirst(drive + 2).drop { !isDrive && $0 == "Documents" }
        return ([NSLocalizedString("iCloud Drive", comment: "")] + inside).joined(separator: " › ")
    }
}
