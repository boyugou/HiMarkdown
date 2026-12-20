import AppKit
import MarkdownExport

/// Launch-time export verification seam. The PDF / PNG / self-contained-HTML
/// export paths drive WKWebView (paginated print, full-page snapshot, math and
/// Mermaid pre-render), which needs a windowed AppKit run loop the headless
/// SwiftPM test runner lacks (it traps). A CI/dev check sets
/// `HIMARKDOWN_EXPORT_SOURCE` / `HIMARKDOWN_EXPORT_OUT` (and optional
/// `HIMARKDOWN_EXPORT_FORMAT` = pdf|png|html|epub) to render that document — where the
/// run loop is live — and exit with the result. `script/verify_macos_export.sh`
/// drives it. No effect in normal use.
enum MarkdownExportVerificationLaunch {
    /// True when the launch environment requests an export check, so the scene
    /// and the rest of `applicationDidFinishLaunching` can skip normal startup.
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["HIMARKDOWN_EXPORT_OUT"] != nil
    }

    /// Runs the requested export and terminates the process. Call only when
    /// `isRequested` is true.
    @MainActor
    static func run() {
        guard let srcPath = ProcessInfo.processInfo.environment["HIMARKDOWN_EXPORT_SOURCE"],
              let outPath = ProcessInfo.processInfo.environment["HIMARKDOWN_EXPORT_OUT"]
        else { return }
        let format = ProcessInfo.processInfo.environment["HIMARKDOWN_EXPORT_FORMAT"] ?? "pdf"
        Task { @MainActor in
            do {
                let source = try String(contentsOfFile: srcPath, encoding: .utf8)
                let out = URL(fileURLWithPath: outPath)
                switch format {
                case "png":
                    try await MarkdownImageExporter.writePNG(from: source, title: "Export Check", to: out)
                case "html":
                    try await MarkdownExportWriter.writeSelfContainedHTML(
                        source: source,
                        title: "Export Check",
                        to: out
                    )
                case "epub":
                    // Math pre-renders to inline SVG (JSCore) and Mermaid diagrams
                    // render to bundled PNGs through an offscreen WebKit view — the
                    // live run loop this launch seam provides is what lets the
                    // Mermaid provider run (the headless test runner can't).
                    guard let data = await MarkdownEPUBExporter.epubData(
                        from: source, title: "Export Check",
                        mermaidImageProvider: MarkdownEPUBMermaidProvider.provider()
                    ) else {
                        FileHandle.standardError.write(Data("epub export produced no data\n".utf8))
                        _exit(1)
                    }
                    try data.write(to: out, options: .atomic)
                default:
                    try await MarkdownPDFExporter.writePDF(from: source, title: "Export Check", to: out)
                }
                // The artifact is written atomically before this point. Exit
                // immediately via `_exit` rather than `exit`/`NSApp.terminate`,
                // which run AppKit/atexit teardown mid-launch and trap.
                _exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(format) export check failed: \(error)\n".utf8))
                _exit(1)
            }
        }
    }
}
