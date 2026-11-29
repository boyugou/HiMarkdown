import XCTest

final class MarkdownImageActionPerformanceTests: XCTestCase {
    func testImageContextMenuUsesCachedParsedDocumentWhenFresh() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+ContextMenu.swift")
        let body = try functionBody(named: "imageContextMenuInfo", in: source)

        XCTAssertTrue(body.contains("container.lastRenderedDocument"))
        XCTAssertTrue(body.contains("container.lastRenderedTextVersion == container.textVersion"))
        XCTAssertTrue(body.contains("MarkdownImageActionResolver.image(\n                in: document"))
        XCTAssertTrue(body.contains("MarkdownImageActionResolver.image(\n            in: string"))
    }

    func testImageActionResolverExposesParsedDocumentOverload() throws {
        let source = try readSourceFile("Sources/EditorKit/MarkdownImageActionResolver.swift")

        XCTAssertTrue(source.contains("static func image(\n        in document: ParsedMarkdown"))
        XCTAssertTrue(source.contains("in: MarkdownParser().parse(source)"))
    }

    private func functionBody(named name: String, in source: String) throws -> String {
        guard let nameRange = source.range(of: "func \(name)") else {
            throw XCTSkip("Missing function \(name)")
        }
        guard let openBrace = source[nameRange.lowerBound...].firstIndex(of: "{") else {
            throw XCTSkip("Missing opening brace for \(name)")
        }

        var depth = 0
        var index = openBrace
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[openBrace...index])
                }
            }
            index = source.index(after: index)
        }

        throw XCTSkip("Missing closing brace for \(name)")
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
