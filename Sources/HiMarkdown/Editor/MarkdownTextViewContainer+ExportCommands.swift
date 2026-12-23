import AppKit
import MarkdownExport
import SwiftUI

extension MarkdownTextViewContainer {
    @objc func exportAsRTF() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        MarkdownExportPanelConfiguration.rtf(documentURL: snapshot.documentURL).apply(to: panel)
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            // The emitter is a pure, non-isolated function (no MathJax/Mermaid
            // dependency, unlike HTML/PNG/PDF/EPUB) — running it on the main
            // actor blocks the UI for the full parse-and-build duration on a
            // large document, for no reason.
            Task.detached(priority: .userInitiated) { [weak window] in
                do {
                    try MarkdownExportWriter.writeRTF(
                        source: snapshot.source, to: url, syntaxOptions: snapshot.syntaxOptions
                    )
                    await Self.didFinishExport(to: url)
                } catch {
                    await Self.postExportError(format: "RTF", url: url, error: error, in: window)
                }
            }
        }
    }

    @objc func exportAsDOCX() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        MarkdownExportPanelConfiguration.docx(documentURL: snapshot.documentURL).apply(to: panel)
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            // Same rationale as RTF above: no MathJax/Mermaid dependency, so
            // the whole parse/build/zip/write can run off the main actor.
            Task.detached(priority: .userInitiated) { [weak window] in
                do {
                    try MarkdownExportWriter.writeDOCX(
                        source: snapshot.source, to: url, syntaxOptions: snapshot.syntaxOptions,
                        imageBaseURL: snapshot.imageBaseURL, documentURL: snapshot.documentURL,
                        workspaceFolderURL: snapshot.workspaceFolderURL
                    )
                    await Self.didFinishExport(to: url)
                } catch {
                    await Self.postExportError(format: "Word", url: url, error: error, in: window)
                }
            }
        }
    }

    @objc func exportAsPNG() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.png(documentURL: snapshot.documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak window] in
                do {
                    try await MarkdownImageExporter.writePNG(
                        from: snapshot.source, title: title, to: url, syntaxOptions: snapshot.syntaxOptions,
                        imageBaseURL: snapshot.imageBaseURL, documentURL: snapshot.documentURL,
                        workspaceFolderURL: snapshot.workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "Image", url: url, error: error, in: window)
                }
            }
        }
    }

    @objc func exportAsPDF() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.pdf(documentURL: snapshot.documentURL)
        configuration.apply(to: panel)
        let pages = PDFPageSetupModel(setup: .stored())
        let pageControls = NSHostingView(rootView: PDFPageSetupView(model: pages))
        pageControls.setFrameSize(pageControls.fittingSize)
        panel.accessoryView = pageControls
        let title = configuration.documentTitle
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            let setup = pages.setup
            setup.store()
            Task { @MainActor [weak window] in
                do {
                    try await MarkdownPDFExporter.writePDF(
                        from: snapshot.source, title: title, to: url, setup: setup,
                        syntaxOptions: snapshot.syntaxOptions,
                        imageBaseURL: snapshot.imageBaseURL, documentURL: snapshot.documentURL,
                        workspaceFolderURL: snapshot.workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "PDF", url: url, error: error, in: window)
                }
            }
        }
    }

    @objc func exportAsHTML() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.html(documentURL: snapshot.documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak window] in
                do {
                    try await MarkdownExportWriter.writeSelfContainedHTML(
                        source: snapshot.source, title: title, to: url, syntaxOptions: snapshot.syntaxOptions,
                        imageBaseURL: snapshot.imageBaseURL, documentURL: snapshot.documentURL,
                        workspaceFolderURL: snapshot.workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "HTML", url: url, error: error, in: window)
                }
            }
        }
    }

    @objc func exportAsHTMLWithoutStyles() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        let configuration = MarkdownExportPanelConfiguration.htmlWithoutStyles(documentURL: snapshot.documentURL)
        configuration.apply(to: panel)
        let title = configuration.documentTitle
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak window] in
                do {
                    try await MarkdownExportWriter.writeHTMLWithoutStyles(
                        source: snapshot.source, title: title, to: url, syntaxOptions: snapshot.syntaxOptions,
                        imageBaseURL: snapshot.imageBaseURL, documentURL: snapshot.documentURL,
                        workspaceFolderURL: snapshot.workspaceFolderURL
                    )
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "HTML", url: url, error: error, in: window)
                }
            }
        }
    }

    @objc func exportAsEPUB() {
        guard let window = textView.window, window.isKeyWindow else { return }
        let snapshot = documentOutputSnapshot()
        let panel = NSSavePanel()
        MarkdownExportPanelConfiguration.epub(documentURL: snapshot.documentURL).apply(to: panel)
        let title = snapshot.documentURL?.deletingPathExtension().lastPathComponent
        panel.beginSheetModal(for: window) { [weak window] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak window] in
                // Render each Mermaid diagram to a bundled PNG (light theme, to
                // match the export CSS), the same offscreen-WebKit path the
                // HTML/PDF exports use.
                let epubData = await MarkdownExportImageScope.holdingDocumentScope(
                    for: snapshot.documentURL,
                    workspaceFolderURL: snapshot.workspaceFolderURL
                ) {
                    await MarkdownEPUBExporter.epubData(
                        from: snapshot.source, title: title, syntaxOptions: snapshot.syntaxOptions,
                        imageBaseURL: snapshot.imageBaseURL,
                        readImage: MarkdownExportImageScope.assetReader,
                        mermaidImageProvider: MarkdownEPUBMermaidProvider.provider()
                    )
                }
                do {
                    guard let data = epubData else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: url, options: .atomic)
                    Self.didFinishExport(to: url)
                } catch {
                    Self.postExportError(format: "EPUB", url: url, error: error, in: window)
                }
            }
        }
    }

    /// Reveals a just-exported file in Finder when the preference is enabled.
    private static func didFinishExport(to url: URL) {
        guard EditorPreferences.revealExportedFile() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private static func postExportError(format: String, url: URL, error: Error, in window: NSWindow?) {
        HiMarkdownExportErrorNotification(format: format, url: url, error: error).post(in: window)
    }
}
