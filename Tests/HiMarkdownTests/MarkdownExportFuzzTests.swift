import MarkdownCore
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport

/// Property tests over the export emitters: for seeded-random Markdown
/// composed from every construct family, the DOCX body must be well-formed
/// XML (Word rejects the whole package otherwise) and the HTML document
/// must contain no XML-illegal control characters. Fixed-point tests pin
/// known shapes; this guards the combination space.
final class MarkdownExportFuzzTests: XCTestCase {
    private func randomDocument(using rng: inout SeededGenerator) -> String {
        let fragments = [
            "# Head *em* `c`", "plain **bold _nested_** text", "- item [x](u)",
            "- [ ] task ~~s~~", "1. one $a^2$", "> quote ==hi==",
            "| A | B |", "|---|---|", "| 1 | $x$ |",
            "```swift", "let x = \"|\"", "```", "$$", "x = 1", "$$",
            "![alt](data:image/png;base64,AA==)", "term", ": definition",
            "[^1]: note", "ref[^1]", "***", "<kbd>K</kbd> <u>u</u>",
            "[[wiki|show]]", "#tag :smile:", "    indented code",
            "a\\|b \\* c", "<!-- comment -->", "",
            "- ```swift", "- ## *H* #", "1. ~~~", "  ```", "   ~~~", "  text in item", "      text far in",
            "    - nested",
            "<!-- a --> tail", "[ref]:", "/url \"title\"", "[ref]: /url \"t\" ok", "- # heading", ">     code", ">"
        ]
        var lines: [String] = []
        for _ in 0..<Int.random(in: 5...30, using: &rng) {
            lines.append(fragments[Int.random(in: 0..<fragments.count, using: &rng)])
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func testRandomDocumentsExportWellFormedDOCXBodies() throws {
        var rng = SeededGenerator(state: 0xD0C5)
        for round in 0..<40 {
            let source = randomDocument(using: &rng)
            guard let data = MarkdownDOCXExporter.docxData(from: source) else {
                XCTFail("docxData nil for round \(round): \(source.prefix(120))")
                continue
            }
            // Unzip-free check: extract document.xml from the stored archive
            // by re-running the builder, the part Word parses strictly.
            let parsed = MarkdownParser().parse(source)
            let builder = MarkdownDOCXExporter.DocumentBuilder(
                parsed: parsed,
                syntaxOptions: .default,
                imageBaseURL: nil
            )
            // The builder emits the body fragment; wrap it with the
            // namespace declarations the package's document.xml carries.
            let xml = """
            <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
            xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" \
            xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" \
            xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" \
            xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>\(builder.buildDocumentXML())</w:body></w:document>
            """
            XCTAssertNoThrow(
                try XMLDocument(xmlString: xml),
                "round \(round): document.xml must be well-formed for: \(source.prefix(160))"
            )
            XCTAssertGreaterThan(data.count, 0)
        }
    }

    func testRandomDocumentsExportControlCleanHTML() {
        var rng = SeededGenerator(state: 0x47A1)
        for round in 0..<40 {
            let source = randomDocument(using: &rng) + "\u{0007}tail\n"
            let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "F")
            XCTAssertFalse(
                html.unicodeScalars.contains { $0.value < 0x20 && $0 != "\n" && $0 != "\t" && $0 != "\r" },
                "round \(round): no XML-illegal controls in the document"
            )
            XCTAssertTrue(html.contains("<!DOCTYPE html>") || html.contains("<html"))
        }
    }
}
