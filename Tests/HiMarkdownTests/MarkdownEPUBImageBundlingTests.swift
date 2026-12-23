import AppKit
import XCTest
@testable import MarkdownExport

/// Verifies that an EPUB of an image-bearing document bundles the local image
/// files into the package, lists them in the manifest, and rewrites the body's
/// `<img src>` to the package path — while leaving remote and unresolvable
/// references untouched. Extraction goes through `/usr/bin/unzip` so an
/// independent ZIP parser confirms the archive.
@MainActor
final class MarkdownEPUBImageBundlingTests: XCTestCase {
    // A real 1x1 transparent PNG.
    private let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    private let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("epub-img-\(UUID().uuidString)")

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testBundlesLocalImageAndRewritesReference() async throws {
        let pngData = Data(base64Encoded: pngBase64)!
        try pngData.write(to: dir.appendingPathComponent("pic.png"))
        let source = """
        # Gallery

        ![pic](pic.png)
        ![remote](https://example.com/y.png)
        ![gone](missing.png)
        """
        let renderedEpub = await MarkdownEPUBExporter.epubData(from: source, title: "Gallery", imageBaseURL: dir)
        let epub = try XCTUnwrap(renderedEpub)

        // 1. The image file is in the package with the exact bytes.
        let bundled = try extractData(epub, entry: "OEBPS/images/img-1.png")
        XCTAssertEqual(bundled, pngData)

        // 2. The manifest lists exactly that one image with the PNG media type.
        let opf = try extractString(epub, entry: "OEBPS/content.opf")
        XCTAssertTrue(opf.contains(#"<item id="img-1" href="images/img-1.png" media-type="image/png"/>"#), opf)
        XCTAssertFalse(opf.contains(#"id="img-2""#), "only the resolvable local image should be bundled")

        // 3. The body references the package path, not the original relative path.
        let content = try extractString(epub, entry: "OEBPS/content.xhtml")
        XCTAssertTrue(content.contains("images/img-1.png"))
        XCTAssertFalse(content.contains(#"src="pic.png""#))

        // 4. Remote and unresolvable references are left untouched and add no items.
        XCTAssertTrue(content.contains("https://example.com/y.png"))
        XCTAssertTrue(content.contains("missing.png"))
    }

    func testRepeatedImageReferenceIsBundledOnce() async throws {
        let pngData = Data(base64Encoded: pngBase64)!
        try pngData.write(to: dir.appendingPathComponent("shared.png"))
        let source = """
        # Twice

        ![first](shared.png)

        ![second](shared.png)
        """
        let renderedEpub = await MarkdownEPUBExporter.epubData(from: source, title: "Twice", imageBaseURL: dir)
        let epub = try XCTUnwrap(renderedEpub)

        // One physical image entry, one manifest item — not two.
        let names = try entries(epub).filter { $0.hasPrefix("OEBPS/images/") }
        XCTAssertEqual(names, ["OEBPS/images/img-1.png"])
        let opf = try extractString(epub, entry: "OEBPS/content.opf")
        XCTAssertFalse(opf.contains(#"id="img-2""#))
        // Both references point at the single bundled file.
        let content = try extractString(epub, entry: "OEBPS/content.xhtml")
        let occurrences = content.components(separatedBy: "images/img-1.png").count - 1
        XCTAssertEqual(occurrences, 2, "both <img> tags should reference the deduped path")
    }

    func testFrontMatterCoverImageIsBundledAndFlagged() async throws {
        let pngData = Data(base64Encoded: pngBase64)!
        try pngData.write(to: dir.appendingPathComponent("front.png"))
        let source = """
        ---
        cover-image: front.png
        ---
        # Book

        Body text.
        """
        let renderedEpub = await MarkdownEPUBExporter.epubData(from: source, title: "Book", imageBaseURL: dir)
        let epub = try XCTUnwrap(renderedEpub)

        XCTAssertEqual(try extractData(epub, entry: "OEBPS/images/cover.png"), pngData)
        let opf = try extractString(epub, entry: "OEBPS/content.opf")
        XCTAssertTrue(
            opf
                .contains(
                    #"<item id="cover-image" href="images/cover.png" media-type="image/png" properties="cover-image"/>"#
                ),
            opf
        )
        XCTAssertTrue(opf.contains(#"<meta name="cover" content="cover-image"/>"#), opf)
    }

    func testNoCoverImageAddsNoCoverEntry() async throws {
        let renderedEpub = await MarkdownEPUBExporter.epubData(from: "# Plain\n\nNo cover.", title: "Plain")
        let epub = try XCTUnwrap(renderedEpub)
        let opf = try extractString(epub, entry: "OEBPS/content.opf")
        XCTAssertFalse(opf.contains("cover-image"))
        XCTAssertFalse(opf.contains(#"name="cover""#))
    }

    func testMermaidDiagramBundledWhenProviderSuppliesImage() async throws {
        let source = """
        # Diagrams

        ```mermaid
        graph TD; A-->B;
        ```
        """
        let renderedEpub = await MarkdownEPUBExporter.epubData(
            from: source, title: "Diagrams", imageBaseURL: dir,
            diagramProvider: { _ in SampleDiagram.picture() }
        )
        let epub = try XCTUnwrap(renderedEpub)
        let image = try XCTUnwrap(NSImage(data: extractData(epub, entry: "OEBPS/images/diagram-1.png")))
        XCTAssertEqual(image.size.width, 360, "three pixels for a point")
        let opf = try extractString(epub, entry: "OEBPS/content.opf")
        XCTAssertTrue(opf.contains(#"<item id="diagram-1" href="images/diagram-1.png" media-type="image/png"/>"#), opf)
        let content = try extractString(epub, entry: "OEBPS/content.xhtml")
        XCTAssertTrue(content.contains(#"src="images/diagram-1.png""#))
        XCTAssertTrue(content.contains("width: 120px; max-width: 100%"), "a book shows it as large as the editor")
        XCTAssertFalse(content.contains(#"class="mermaid""#), "the mermaid <pre> should be replaced by an <img>")
    }

    func testMermaidLeftAsSourceWhenProviderHasNoImage() async throws {
        let source = "# D\n\n```mermaid\ngraph TD; A-->B;\n```\n"
        let renderedEpub = await MarkdownEPUBExporter.epubData(
            from: source,
            title: "D",
            diagramProvider: { _ in nil }
        )
        let epub = try XCTUnwrap(renderedEpub)
        let names = try entries(epub).filter { $0.contains("/diagram-") }
        XCTAssertTrue(names.isEmpty, "no diagram image is bundled when the provider returns nil")
    }

    func testMermaidProviderIsInvokedWithEachDiagramSource() async throws {
        let source = """
        # Two Diagrams

        ```mermaid
        graph TD; A-->B;
        ```

        ```mermaid
        graph LR; C-->D;
        ```
        """
        // A test double capturing the sources it is asked to render. Records the
        // stripped diagram body the exporter passes for each fence.
        actor CallLog {
            var sources: [String] = []
            func record(_ s: String) { sources.append(s) }
        }
        let log = CallLog()
        let renderedEpub = await MarkdownEPUBExporter.epubData(
            from: source, title: "Two Diagrams",
            diagramProvider: { diagram in
                await log.record(diagram)
                return SampleDiagram.picture()
            }
        )
        let epub = try XCTUnwrap(renderedEpub)

        // Both diagrams are bundled as distinct image files and referenced.
        let names = try entries(epub).filter { $0.contains("/diagram-") }.sorted()
        XCTAssertEqual(names, ["OEBPS/images/diagram-1.png", "OEBPS/images/diagram-2.png"])
        let content = try extractString(epub, entry: "OEBPS/content.xhtml")
        XCTAssertTrue(content.contains("images/diagram-1.png"))
        XCTAssertTrue(content.contains("images/diagram-2.png"))
        XCTAssertFalse(content.contains(#"class="mermaid""#), "both mermaid <pre> blocks should be replaced")

        // The provider saw each diagram's body (the exporter probes stripped
        // first, so the recorded source is the diagram DSL without fence noise).
        let recorded = await log.sources
        XCTAssertTrue(
            recorded.contains { $0.contains("graph TD; A-->B;") },
            "provider was asked to render the first diagram: \(recorded)"
        )
        XCTAssertTrue(
            recorded.contains { $0.contains("graph LR; C-->D;") },
            "provider was asked to render the second diagram: \(recorded)"
        )
    }

    func testNoImagesYieldsNoImageEntries() async throws {
        let renderedEpub = await MarkdownEPUBExporter.epubData(from: "# Plain\n\nNo pictures here.", title: "Plain")
        let epub = try XCTUnwrap(renderedEpub)
        let names = try entries(epub)
        XCTAssertFalse(
            names.contains { $0.hasPrefix("OEBPS/images/") },
            "a no-image document must add no image entries"
        )
        XCTAssertTrue(names.contains("OEBPS/content.opf"))
    }

    // MARK: - unzip helpers

    private func writeEPUB(_ epub: Data) throws -> URL {
        let url = dir.appendingPathComponent("book-\(UUID().uuidString).epub")
        try epub.write(to: url)
        return url
    }

    private func extractData(_ epub: Data, entry: String) throws -> Data {
        try runUnzipData(["-p", try writeEPUB(epub).path, entry])
    }

    private func extractString(_ epub: Data, entry: String) throws -> String {
        String(decoding: try extractData(epub, entry: entry), as: UTF8.self)
    }

    private func entries(_ epub: Data) throws -> [String] {
        let listing = String(decoding: try runUnzipData(["-Z1", try writeEPUB(epub).path]), as: UTF8.self)
        return listing.split(separator: "\n").map(String.init)
    }

    private func runUnzipData(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }
}
