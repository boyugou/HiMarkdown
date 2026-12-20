import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Headless-safe coverage for the Mermaid renderer's synchronous surface.
/// The actual WKWebView render to NSImage requires a window server and is
/// verified by hand (it renders a flowchart to an image in ~0.65 s offline);
/// it is intentionally not asserted here so the suite stays headless-CI-safe.
@MainActor
final class MermaidDiagramRendererTests: XCTestCase {
    func testFirstImageRequestReturnsNilAndKicksAsyncRender() {
        // image(for:) is non-blocking: a cache miss returns nil immediately
        // (the diagram renders asynchronously off the main run loop).
        let result = MermaidDiagramRenderer.shared.image(
            for: "graph TD; A-->B",
            theme: .dark,
            pointSize: 16
        )
        XCTAssertNil(result)
    }

    func testThemeResolvesFromAppearance() {
        XCTAssertEqual(MermaidDiagramRenderer.Theme.resolve(from: NSAppearance(named: .darkAqua)), .dark)
        XCTAssertEqual(MermaidDiagramRenderer.Theme.resolve(from: NSAppearance(named: .aqua)), .light)
        XCTAssertEqual(MermaidDiagramRenderer.Theme.resolve(from: nil), .light)
    }

    func testVendoredBundleIsPackaged() {
        // The 3.3 MB IIFE must ship in the resource bundle or in-editor
        // diagrams silently never render.
        let url = VendoredResource.url("mermaid.bundle", withExtension: "js")
        XCTAssertNotNil(url, "mermaid.bundle.js must be bundled as a package resource")
    }

    func testHarnessReadinessDoesNotDependSolelyOnAnimationFrame() {
        // The render runs in an off-screen window where requestAnimationFrame is
        // paused, so the readiness gate must not block solely on rAF or the render
        // hangs until timeout and falls back to source. A setTimeout fallback must
        // race it.
        let html = MermaidDiagramHarness.html(source: "graph LR\n A-->B", theme: "light", vendoredJS: "")
        XCTAssertTrue(html.contains("__mermaidReady"), "harness signals readiness")
        XCTAssertTrue(html.contains("requestAnimationFrame"), "harness still prefers a real frame when visible")
        XCTAssertTrue(
            html.contains("setTimeout"),
            "harness must have a timer fallback so an off-screen render isn't gated on paused rAF"
        )
    }
}
