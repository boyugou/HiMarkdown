import AppKit
import UniformTypeIdentifiers

struct MarkdownImagePanelConfiguration {
    let title: String
    let message: String
    let prompt: String
    let allowedContentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let canChooseDirectories: Bool
    let canChooseFiles: Bool

    static let openImage = MarkdownImagePanelConfiguration(
        title: "Insert Image",
        message: "Choose an image file to reference from this Markdown document.",
        prompt: "Insert",
        allowedContentTypes: [.image],
        allowsMultipleSelection: false,
        canChooseDirectories: false,
        canChooseFiles: true
    )

    @MainActor
    func apply(to panel: NSOpenPanel) {
        panel.title = title
        panel.message = message
        panel.prompt = prompt
        panel.allowedContentTypes = allowedContentTypes
        panel.allowsMultipleSelection = allowsMultipleSelection
        panel.canChooseDirectories = canChooseDirectories
        panel.canChooseFiles = canChooseFiles
    }
}
