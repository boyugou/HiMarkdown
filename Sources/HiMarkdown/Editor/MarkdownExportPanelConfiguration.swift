import AppKit
import UniformTypeIdentifiers

struct MarkdownExportPanelConfiguration {
    let title: String
    let message: String
    let prompt: String
    let allowedContentTypes: [UTType]
    let nameFieldStringValue: String
    let directoryURL: URL?
    let documentTitle: String

    static func html(documentURL: URL?, defaults: UserDefaults = .standard) -> MarkdownExportPanelConfiguration {
        configuration(
            title: "Export as HTML",
            extension: "html",
            type: .html,
            message: "Export this document as a standalone HTML file.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    static func htmlWithoutStyles(
        documentURL: URL?,
        defaults: UserDefaults = .standard
    ) -> MarkdownExportPanelConfiguration {
        configuration(
            title: "Export as HTML (No Styles)",
            extension: "html",
            type: .html,
            message: "Export semantic HTML without the theme stylesheet.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    static func pdf(documentURL: URL?, defaults: UserDefaults = .standard) -> MarkdownExportPanelConfiguration {
        configuration(
            title: "Export as PDF",
            extension: "pdf",
            type: .pdf,
            message: "Export this document as a paginated PDF file.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    static func rtf(documentURL: URL?, defaults: UserDefaults = .standard) -> MarkdownExportPanelConfiguration {
        configuration(
            title: "Export as RTF",
            extension: "rtf",
            type: .rtf,
            message: "Export this document as a rich text file.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    static func docx(documentURL: URL?, defaults: UserDefaults = .standard) -> MarkdownExportPanelConfiguration {
        let docxType = UTType("org.openxmlformats.wordprocessingml.document")
            ?? UTType(filenameExtension: "docx")
            ?? .data
        return configuration(
            title: "Export as Word",
            extension: "docx",
            type: docxType,
            message: "Export this document as a Word (.docx) file.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    static func png(documentURL: URL?, defaults: UserDefaults = .standard) -> MarkdownExportPanelConfiguration {
        configuration(
            title: "Export as Image",
            extension: "png",
            type: .png,
            message: "Export this document as a PNG image.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    static func epub(documentURL: URL?, defaults: UserDefaults = .standard) -> MarkdownExportPanelConfiguration {
        let epubType = UTType.epub
        return configuration(
            title: "Export as EPUB",
            extension: "epub",
            type: epubType,
            message: "Export this document as an EPUB e-book.",
            documentURL: documentURL,
            defaults: defaults
        )
    }

    @MainActor
    func apply(to panel: NSSavePanel) {
        panel.title = title
        panel.message = message
        panel.prompt = prompt
        panel.allowedContentTypes = allowedContentTypes
        panel.nameFieldStringValue = nameFieldStringValue
        panel.directoryURL = directoryURL
        panel.canCreateDirectories = true
    }

    private static func configuration(
        title: String,
        extension fileExtension: String,
        type: UTType,
        message: String,
        documentURL: URL?,
        defaults: UserDefaults
    ) -> MarkdownExportPanelConfiguration {
        let documentTitle = documentURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        let folder = EditorPreferences.exportDefaultFolder(in: defaults)
        return MarkdownExportPanelConfiguration(
            title: L(title),
            message: L(message),
            prompt: L("Export"),
            allowedContentTypes: [type],
            nameFieldStringValue: "\(documentTitle).\(fileExtension)",
            directoryURL: folder.directoryURL(for: documentURL),
            documentTitle: documentTitle
        )
    }
}
