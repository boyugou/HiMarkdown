import XCTest

final class MarkdownInteractionHitTestingPerformanceTests: XCTestCase {
    func testImagePreviewHitTestingScansOnlyTheClickRect() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+ImagePreviewInteraction.swift")
        let body = try functionBody(named: "func imagePreview", in: source)

        XCTAssertTrue(body.contains("let hitRect = NSRect"))
        XCTAssertTrue(body.contains("visibleCharacterRange(for: hitRect)"))
        XCTAssertFalse(body.contains("NSRange(location: 0, length: textStorage.length)"))
    }

    func testMathFencePanelLookupScansOnlyFenceNeighborhood() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+MathFenceGlyphs.swift")
        let body = try functionBody(named: "private func mathFencePanel", in: source)

        XCTAssertTrue(body.contains("near sourceRect"))
        XCTAssertTrue(body.contains("codeBlockPanels(in: sourceRect)"))
        XCTAssertFalse(body.contains("codeBlockPanels().first"))
    }

    private func functionBody(named marker: String, in source: String) throws -> Substring {
        let start = try XCTUnwrap(source.range(of: marker))
        let tail = source[start.lowerBound...]
        let nextFunction = tail.range(
            of: "\n    func ",
            options: [],
            range: tail.index(after: tail.startIndex)..<tail.endIndex
        )
            ?? tail.range(
                of: "\n    private func ",
                options: [],
                range: tail.index(after: tail.startIndex)..<tail.endIndex
            )
        return nextFunction.map { source[start.lowerBound..<$0.lowerBound] } ?? tail
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
