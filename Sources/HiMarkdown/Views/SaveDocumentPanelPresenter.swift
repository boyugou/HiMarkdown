import AppKit
import Foundation

@MainActor
struct SaveDocumentPanelPresenter {
    private let selectURL: @MainActor (MarkdownDocumentPanelConfiguration) -> URL?

    init(
        selectURL: @escaping @MainActor (MarkdownDocumentPanelConfiguration) -> URL? = SaveDocumentPanelPresenter
            .presentSavePanel
    ) {
        self.selectURL = selectURL
    }

    func selectedURL(for document: MarkdownDocument) -> URL? {
        let configuration = MarkdownDocumentPanelConfiguration
            .save(defaultFileName: MarkdownSaveURLResolver.defaultFileName(for: document))
        return selectURL(configuration)
    }

    private static func presentSavePanel(configuration: MarkdownDocumentPanelConfiguration) -> URL? {
        let panel = NSSavePanel()
        configuration.apply(to: panel)

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
