import MarkdownExport
import PhotosUI
import PlatformKit
import UIKit
import UniformTypeIdentifiers

/// Inserting an image from the photo library into the document: pick a photo
/// (PHPicker, which needs no library permission and runs out of process), copy
/// it next to the document, and insert a relative `![](file)` reference the
/// renderer resolves against the document's folder. The image file is a sibling
/// of the `.md`, which the My Files browser hides (it lists only folders and
/// Markdown), so it does not clutter the list.
extension EditorViewController: PHPickerViewControllerDelegate {
    func presentImagePicker() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        picker.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        present(picker, animated: true)
    }

    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        let typeID = UTType.image.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeID) else { return }

        provider.loadFileRepresentation(forTypeIdentifier: typeID) { [weak self] url, _ in
            // The temporary URL is valid only inside this callback; read the bytes
            // here and choose an extension, then hop to the main actor to write
            // beside the document and insert the reference.
            guard let url, let data = try? Data(regularFileAt: url) else { return }
            let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
            DispatchQueue.main.async {
                self?.writeAndInsertImage(data: data, fileExtension: ext)
            }
        }
    }

    private func askForPictureFolder(then insert: @escaping () -> Void) {
        let alert = UIAlertController(
            title: NSLocalizedString("Choose this document's folder", comment: ""),
            message: NSLocalizedString(
                "Pictures are stored beside the document, so Hi Markdown needs access to its folder.", comment: ""
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert
            .addAction(
                UIAlertAction(
                    title: NSLocalizedString("Choose Folder…", comment: ""),
                    style: .default
                ) { [weak self] _ in
                    self?.chooseFolder(then: insert)
                }
            )
        present(alert, animated: true)
    }

    /// Writes `data` as a new image file beside the open document and inserts a
    /// relative `![](file)` reference at the caret. Shared by the PHPicker path
    /// and the editor's drag-and-drop drop path (see
    /// `EditorViewController+DragDrop`), so a dropped image becomes a sibling-file
    /// reference — never an `NSTextAttachment`, which would break source fidelity.
    func writeAndInsertImage(data: Data, fileExtension ext: String, pastedImage: MarkdownPastedImage? = nil) {
        guard canKeepOpen, controller.textView.isEditable else { return }
        let directory = documentFileURL.deletingLastPathComponent()
        let name = "image-\(UUID().uuidString.prefix(8)).\(ext)"
        let target = directory.appendingPathComponent(name)
        do {
            try data.write(to: target, options: .atomic)
        } catch {
            if let pastedImage {
                controller.insertImageReference(destination: pastedImage.embeddedDestination)
                return
            }
            if lacksFolder {
                askForPictureFolder { [weak self] in self?.writeAndInsertImage(data: data, fileExtension: ext) }
            } else {
                presentPictureFailure(error)
            }
            return
        }
        controller.insertImageReference(destination: name)
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
