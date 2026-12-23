import UIKit

/// Sharing the document itself, and exporting it in other formats.
extension EditorViewController {
    /// A single export choice: its menu title, SF Symbol, and the render-and-share
    /// operation. One descriptor list backs both the options-menu Export submenu
    /// and the ⌘⇧E action sheet, so both offer the same set through the same
    /// `shareRendered` path.
    private struct ExportChoice {
        let title: String
        let symbol: String
        let run: (EditorViewController) -> Void
    }

    private var exportChoices: [ExportChoice] {
        [
            ExportChoice(
                title: NSLocalizedString("Share as HTML", comment: ""),
                symbol: "chevron.left.forwardslash.chevron.right"
            ) { editor in
                editor.shareRendered { try await DocumentExport.htmlFileURL(source: $0, title: $1, documentURL: $2) }
            },
            ExportChoice(title: NSLocalizedString("Share as PDF", comment: ""), symbol: "doc.richtext") { editor in
                editor.shareRendered { try await DocumentExport.pdfFileURL(source: $0, title: $1, documentURL: $2) }
            },
            ExportChoice(title: NSLocalizedString("Share as EPUB", comment: ""), symbol: "book") { editor in
                editor.shareRendered { try await DocumentExport.epubFileURL(source: $0, title: $1, documentURL: $2) }
            },
        ]
    }

    func exportActions() -> [UIAction] {
        exportChoices.map { choice in
            UIAction(title: choice.title, image: UIImage(systemName: choice.symbol)) { [weak self] _ in
                guard let self else { return }
                choice.run(self)
            }
        }
    }

    /// The ⌘⇧E entry point: the options menu's Export submenu is only reachable
    /// by opening the menu, so the keyboard shortcut presents the same choices as
    /// an action sheet anchored to the options button.
    func presentExportOptions() {
        let sheet = UIAlertController(
            title: NSLocalizedString("Export", comment: ""),
            message: nil,
            preferredStyle: .actionSheet
        )
        for choice in exportChoices {
            sheet.addAction(UIAlertAction(title: choice.title, style: .default) { [weak self] _ in
                guard let self else { return }
                choice.run(self)
            })
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = optionsBarButton
        present(sheet, animated: true)
    }

    /// Saves the latest edits, then presents the system share sheet for the
    /// document file so it can be sent to other apps or saved elsewhere.
    func shareDocument() {
        controller.commitPendingInput()
        // Sharing is no edit: a document without changes keeps its date.
        document.autosave { [weak self] success in
            MainActor.assumeIsolated {
                guard let self, self.isDocumentReady else { return }
                guard success else { self.presentSaveFailure(); return }
                let file = self.document.fileURL
                let items = (try? DocumentSharePackage.items(for: file, source: self.controller.source)) ?? [file]
                let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
                activity.popoverPresentationController?.barButtonItem = self.shareBarButton
                self.present(activity, animated: true)
            }
        }
    }

    /// Renders the current source through `makeFile` and presents the share
    /// sheet for the produced file.
    private func shareRendered(_ makeFile: @escaping @MainActor @Sendable (String, String, URL?) async throws -> URL) {
        controller.commitPendingInput()
        let title = document.fileURL.deletingPathExtension().lastPathComponent
        let source = controller.source
        let documentURL = document.fileURL
        Task { @MainActor [weak self] in
            do {
                let url = try await makeFile(source, title, documentURL)
                guard let self else { return }
                let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                activity.popoverPresentationController?.barButtonItem = self.optionsBarButton
                self.present(activity, animated: true)
            } catch {
                guard let self else { return }
                let alert = UIAlertController(
                    title: NSLocalizedString("Couldn't export the document", comment: ""),
                    message: error.localizedDescription,
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
                self.present(alert, animated: true)
            }
        }
    }
}
