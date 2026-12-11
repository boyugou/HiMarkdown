import AppKit
import MarkdownExport

extension MarkdownTextViewContainer {
    @objc func exportAsRTF() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        MarkdownExportPanelConfiguration.rtf(documentURL: documentURL).apply(to: panel)
        let source = textView.string
        let syntaxOptions = syntaxOptions
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            // The emitter is a pure, non-isolated function (no MathJax/Mermaid
            // dependency, unlike HTML/PNG/PDF/EPUB) — running it on the main
            // actor blocks the UI for the full parse-and-build duration on a
            // large document, for no reason.
            Task.detached(priority: .userInitiated) {
                do {
                    try MarkdownExportWriter.writeRTF(source: source, to: url, syntaxOptions: syntaxOptions)
                    await Self.didFinishExport(to: url)
                } catch {
                    await Self.postExportError(format: "RTF", url: url, error: error)
                }
            }
        }
    }

    @objc func exportAsDOCX() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        MarkdownExportPanelConfiguration.docx(documentURL: documentURL).apply(to: panel)
        let source = textView.string
        let syntaxOptions = syntaxOptions
        // Relative image destinations resolve against the document's folder.
        let documentURL = self.documentURL
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let workspaceFolderURL = workspaceImageAccess?.folderURL
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            // Same rationale as RTF above: no MathJax/Mermaid dependency, so
            // the whole parse/build/zip/write can run off the main actor.
            Task.detached(priority: .userInitiated) {
                do {
                    try MarkdownExportWriter.writeDOCX(
                        source: source, to: url, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
                        documentURL: documentURL, workspaceFolderURL: workspaceFolderURL
                    )
                    await Self.didFinishExport(to: url)
                } catch {
                    await Self.postExportError(format: "Word", url: url, error: error)
                }
            }
        }
    }

    @objc func exportAsPNG() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.png(documentURL: documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        let source = textView.string
        let syntaxOptions = syntaxOptions
        let documentURL = self.documentURL
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let workspaceFolderURL = workspaceImageAccess?.folderURL
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await MarkdownImageExporter.writePNG(
                        from: source, title: title, to: url, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
                        documentURL: documentURL, workspaceFolderURL: workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "Image", url: url, error: error)
                }
            }
        }
    }

    @objc func exportAsPDF() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.pdf(documentURL: documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        let source = textView.string
        let syntaxOptions = syntaxOptions
        let documentURL = self.documentURL
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let workspaceFolderURL = workspaceImageAccess?.folderURL
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await MarkdownPDFExporter.writePDF(
                        from: source, title: title, to: url, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
                        documentURL: documentURL, workspaceFolderURL: workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "PDF", url: url, error: error)
                }
            }
        }
    }

    @objc func exportAsHTML() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.html(documentURL: documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        let source = textView.string
        let syntaxOptions = syntaxOptions
        let documentURL = self.documentURL
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let workspaceFolderURL = workspaceImageAccess?.folderURL
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await MarkdownExportWriter.writeSelfContainedHTML(
                        source: source, title: title, to: url, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
                        documentURL: documentURL, workspaceFolderURL: workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "HTML", url: url, error: error)
                }
            }
        }
    }

    @objc func exportAsHTMLWithoutStyles() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.htmlWithoutStyles(documentURL: documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        let source = textView.string
        let syntaxOptions = syntaxOptions
        let documentURL = self.documentURL
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let workspaceFolderURL = workspaceImageAccess?.folderURL
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await MarkdownExportWriter.writeHTMLWithoutStyles(
                        source: source, title: title, to: url, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
                        documentURL: documentURL, workspaceFolderURL: workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "HTML", url: url, error: error)
                }
            }
        }
    }

    @objc func exportAsEPUB() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let panel = NSSavePanel()
        MarkdownExportPanelConfiguration.epub(documentURL: documentURL).apply(to: panel)
        let source = textView.string
        let syntaxOptions = syntaxOptions
        let title: String? = documentURL?.deletingPathExtension().lastPathComponent
        // Bundle the document's local images into the package (resolved against
        // its folder), mirroring the HTML/PDF/PNG handlers above.
        let documentURL = self.documentURL
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let workspaceFolderURL = workspaceImageAccess?.folderURL
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                // Render each Mermaid diagram to a bundled PNG (light theme, to
                // match the export CSS), the same offscreen-WebKit path the
                // HTML/PDF exports use.
                let epubData = await MarkdownExportImageScope.holdingDocumentScope(for: documentURL, workspaceFolderURL: workspaceFolderURL) {
                    await MarkdownEPUBExporter.epubData(
                        from: source, title: title, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
                        readImage: MarkdownExportImageScope.assetReader,
                        mermaidImageProvider: MarkdownEPUBMermaidProvider.provider()
                    )
                }
                guard let data = epubData else { return }
                do {
                    try data.write(to: url, options: .atomic)
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "EPUB", url: url, error: error)
                }
            }
        }
    }

    /// Reveals a just-exported file in Finder when the preference is enabled.
    private static func didFinishExport(to url: URL) {
        guard EditorPreferences.revealExportedFile() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private static func postExportError(format: String, url: URL, error: Error) {
        NotificationCenter.default.post(
            name: .showHiMarkdownExportError,
            object: HiMarkdownExportErrorNotification(format: format, url: url, error: error)
        )
    }
}
