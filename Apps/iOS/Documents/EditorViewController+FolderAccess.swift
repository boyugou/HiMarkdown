import UIKit
import UniformTypeIdentifiers

/// Permission for a single outside file does not cover the folder around it, where the
/// document's pictures are. Choosing that folder once gives it, and adds the folder to
/// the list.
extension EditorViewController {
    /// Whether the document is an outside file whose folder the app may not use.
    var lacksFolder: Bool {
        let folder = document.fileURL.deletingLastPathComponent()
        return folder.path(inside: MyFilesStore.documentsRoot) == nil && locations.location(containing: folder) == nil
    }

    func offerPictureFolder() {
        guard lacksFolder, !hasOfferedPictureFolder, hasAppeared else { return }
        hasOfferedPictureFolder = true
        offerFolder(NSLocalizedString("Pictures need access to this document's folder.", comment: "")) {
            [weak self] in self?.controller.asyncRenderedImageDidBecomeAvailable()
        }
    }

    func offerFolder(_ message: String, then action: @escaping () -> Void) {
        guard let view = viewIfLoaded else { return }
        ActionToast.present(
            in: view,
            message: message,
            actionTitle: NSLocalizedString("Choose Folder…", comment: ""),
            accent: MarkdownAccent.currentColor,
            duration: 12
        ) { [weak self] in self?.chooseFolder(then: action) }
    }

    /// Asks for the document's folder and goes on with `action` once the app may use it.
    func chooseFolder(then action: @escaping () -> Void) {
        onFolderChosen = { [weak self] folder in
            guard let self else { return }
            do {
                try locations.add(folder)
                if lacksFolder {
                    presentWrongFolder(folder, then: action)
                } else {
                    action()
                }
            } catch { presentPictureFailure(error) }
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.directoryURL = document.fileURL.deletingLastPathComponent()
        picker.delegate = self
        present(picker, animated: true)
    }

    private func presentWrongFolder(_ folder: URL, then action: @escaping () -> Void) {
        let alert = UIAlertController(
            title: String(
                format: NSLocalizedString("This document is not in \u{201C}%@\u{201D}", comment: "A folder"),
                folder.lastPathComponent
            ),
            message: nil, preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert
            .addAction(
                UIAlertAction(
                    title: NSLocalizedString("Choose Folder…", comment: ""),
                    style: .default
                ) { [weak self] _ in
                    self?.chooseFolder(then: action)
                }
            )
        present(alert, animated: true)
    }

    func presentPictureFailure(_ error: Error) {
        let alert = UIAlertController(
            title: NSLocalizedString("Couldn't add the image", comment: ""),
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}

extension EditorViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let action = onFolderChosen
        onFolderChosen = nil
        if let folder = urls.first { action?(folder) }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onFolderChosen = nil }
}
