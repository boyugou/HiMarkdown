import AppKit
import UniformTypeIdentifiers

struct MarkdownDocumentPanelConfiguration {
    let title: String
    let message: String
    let prompt: String
    let allowedContentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let canChooseDirectories: Bool
    let canChooseFiles: Bool
    let canCreateDirectories: Bool
    let nameFieldStringValue: String?
    var initialDirectoryURL: URL?

    static let open = MarkdownDocumentPanelConfiguration(
        title: "Open Markdown Document",
        message: "Choose a Markdown or plain text file to edit in Hi Markdown.",
        prompt: "Open",
        allowedContentTypes: [.markdown, .plainText],
        allowsMultipleSelection: false,
        canChooseDirectories: false,
        canChooseFiles: true,
        canCreateDirectories: false,
        nameFieldStringValue: nil
    )

    static let openFolder = MarkdownDocumentPanelConfiguration(
        title: "Open Folder",
        message: "Choose a folder to browse its Markdown files in the sidebar.",
        prompt: "Open",
        allowedContentTypes: [],
        allowsMultipleSelection: false,
        canChooseDirectories: true,
        canChooseFiles: false,
        canCreateDirectories: false,
        nameFieldStringValue: nil
    )

    static func save(defaultFileName: String) -> MarkdownDocumentPanelConfiguration {
        MarkdownDocumentPanelConfiguration(
            title: "Save Markdown Document",
            message: "Save this document as a plain Markdown file.",
            prompt: "Save",
            allowedContentTypes: [.markdown],
            allowsMultipleSelection: false,
            canChooseDirectories: false,
            canChooseFiles: true,
            canCreateDirectories: true,
            nameFieldStringValue: defaultFileName
        )
    }

    @MainActor
    func apply(to panel: NSOpenPanel) {
        panel.title = title
        panel.message = message
        panel.prompt = prompt
        panel.allowedContentTypes = allowedContentTypes
        panel.allowsMultipleSelection = allowsMultipleSelection
        panel.canChooseDirectories = canChooseDirectories
        panel.canChooseFiles = canChooseFiles
        if let initialDirectoryURL { panel.directoryURL = initialDirectoryURL }
    }

    @MainActor
    func apply(to panel: NSSavePanel) {
        panel.title = title
        panel.message = message
        panel.prompt = prompt
        panel.allowedContentTypes = allowedContentTypes
        panel.canCreateDirectories = canCreateDirectories
        if let nameFieldStringValue {
            panel.nameFieldStringValue = nameFieldStringValue
        }
    }
}
