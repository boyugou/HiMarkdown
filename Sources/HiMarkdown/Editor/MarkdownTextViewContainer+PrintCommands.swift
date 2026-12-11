import AppKit

extension MarkdownTextViewContainer {
    @objc func printDocument() {
        guard let window = textView.window, window.isKeyWindow else { return }

        let snapshot = documentOutputSnapshot()
        let title = MarkdownExportPanelConfiguration.pdf(documentURL: snapshot.documentURL).documentTitle
        let printer = MarkdownDocumentPrinter()
        printer.print(
            source: snapshot.source, title: title, syntaxOptions: snapshot.syntaxOptions, in: window,
            imageBaseURL: snapshot.imageBaseURL, documentURL: snapshot.documentURL,
            workspaceFolderURL: snapshot.workspaceFolderURL
        )
    }
}
