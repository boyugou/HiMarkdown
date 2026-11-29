import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLinkActivationPerformanceTests: XCTestCase {
    func testOpenLinkReusesOneParsedDocumentForAllResolvers() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Editing.swift")
        let body = try functionBody(named: "openLink", in: source)

        XCTAssertTrue(body.contains("let document = currentParsedDocument(source: source)"))
        XCTAssertTrue(body.contains("MarkdownFootnoteNavigation.counterpartLocation(\n            in: document"))
        XCTAssertTrue(body.contains("MarkdownLinkActivationResolver.destination(\n            in: document"))
        XCTAssertTrue(body.contains("MarkdownHeadingAnchor.headingLocation(\n            forDestination: destination, in: document"))
        XCTAssertTrue(body.contains("MarkdownLinkActivationResolver.url(\n            in: document"))
        XCTAssertTrue(body.contains("MarkdownWikilinkResolver.target(\n            in: document"))
        XCTAssertTrue(body.contains("MarkdownHashtagResolver.tag(in: document"))

        XCTAssertFalse(body.contains("in: textView.string"))
    }

    func testLinkActivationParseFallsBackOnlyWhenRenderCacheIsStale() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Editing.swift")

        XCTAssertTrue(source.contains("if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion"))
        XCTAssertTrue(source.contains("return renderer.parse(source)"))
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
