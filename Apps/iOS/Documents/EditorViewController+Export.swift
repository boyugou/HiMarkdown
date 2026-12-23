import UIKit

/// Sharing the document itself, and exporting it in other formats.
extension EditorViewController {
    /// A format the document can leave in. The Share button and the ⌘⇧E sheet
    /// offer the same ones.
    private struct Format {
        let title: String
        let symbol: String
        let share: (EditorViewController) -> Void
    }

    private var formats: [Format] {
        [
            Format(
                title: NSLocalizedString("Markdown Document", comment: "Share the file itself"), symbol: "doc.text"
            ) { $0.shareDocument() },
            Format(title: "PDF", symbol: "doc.richtext") { editor in
                editor.shareRendered { try await DocumentExport.pdfFileURL(source: $0, title: $1, documentURL: $2) }
            },
            Format(title: NSLocalizedString("Web Page", comment: "An HTML file"), symbol: "globe") { editor in
                editor.shareRendered { try await DocumentExport.htmlFileURL(source: $0, title: $1, documentURL: $2) }
            },
            Format(title: "EPUB", symbol: "book") { editor in
                editor.shareRendered { try await DocumentExport.epubFileURL(source: $0, title: $1, documentURL: $2) }
            }
        ]
    }

    func makeShareMenu() -> UIMenu {
        UIMenu(children: formats.map { format in
            UIAction(title: format.title, image: UIImage(systemName: format.symbol)) { [weak self] _ in
                if let self { format.share(self) }
            }
        })
    }

    /// The keyboard shortcut cannot open the menu of a button, so it shows the same
    /// choices as a sheet.
    func presentExportOptions() {
        let sheet = UIAlertController(
            title: NSLocalizedString("Export", comment: ""), message: nil, preferredStyle: .actionSheet
        )
        for format in formats {
            sheet.addAction(UIAlertAction(title: format.title, style: .default) { [weak self] _ in
                if let self { format.share(self) }
            })
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = shareBarButton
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
        guard !isExporting else { return }
        isExporting = true
        controller.commitPendingInput()
        let title = document.fileURL.deletingPathExtension().lastPathComponent
        let source = controller.source
        let documentURL = document.fileURL
        Task { @MainActor [weak self] in
            do {
                defer { self?.isExporting = false }
                let url = try await makeFile(source, title, documentURL)
                guard let self else { return }
                let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                activity.popoverPresentationController?.barButtonItem = self.shareBarButton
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
