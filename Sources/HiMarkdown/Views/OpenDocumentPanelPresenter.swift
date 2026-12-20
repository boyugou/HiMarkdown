import AppKit
import Foundation

@MainActor
struct OpenDocumentPanelPresenter {
    private let selectURL: @MainActor (MarkdownDocumentPanelConfiguration) -> URL?

    init(
        selectURL: @escaping @MainActor (MarkdownDocumentPanelConfiguration) -> URL? = OpenDocumentPanelPresenter
            .presentOpenPanel
    ) {
        self.selectURL = selectURL
    }

    func selectedURL() -> URL? {
        selectURL(.open)
    }

    /// Presents a directory-only open panel for choosing a workspace folder.
    func selectedFolderURL(startingAt directory: URL? = nil) -> URL? {
        var configuration = MarkdownDocumentPanelConfiguration.openFolder
        configuration.initialDirectoryURL = directory
        return selectURL(configuration)
    }

    private static func presentOpenPanel(configuration: MarkdownDocumentPanelConfiguration) -> URL? {
        let panel = NSOpenPanel()
        configuration.apply(to: panel)

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
