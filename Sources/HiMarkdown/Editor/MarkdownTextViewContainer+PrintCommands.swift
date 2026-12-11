import AppKit

extension MarkdownTextViewContainer {
    @objc func printDocument() {
        guard let window = textView.window, window.isKeyWindow else { return }

        let title = MarkdownExportPanelConfiguration.pdf(documentURL: documentURL).documentTitle
        let printer = MarkdownDocumentPrinter()
        printer.print(
            source: textView.string, title: title, syntaxOptions: syntaxOptions, in: window,
            imageBaseURL: documentURL?.deletingLastPathComponent(), documentURL: documentURL,
            workspaceFolderURL: workspaceImageAccess?.folderURL
        )
    }
}
