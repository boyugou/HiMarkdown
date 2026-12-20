import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownEquationLabelsTests: XCTestCase {
    private func numbers(_ source: String) -> [String: Int] {
        MarkdownEquationLabels.numbersByLabel(in: MarkdownParser().parse(source), source: source)
    }

    func testExportBodyDoesNotOverrideSelfNumberingBodies() {
        // A body that already self-numbers must not get a second \tag (which would
        // override the author's \tag or force a number onto a \nonumber). The
        // editor suppresses its overlay for exactly these (bodySelfNumbers).
        XCTAssertEqual(MarkdownEquationLabels.exportBody("x = 1 \\tag{a}", number: 5), "x = 1 \\tag{a}")
        XCTAssertEqual(MarkdownEquationLabels.exportBody("a = b \\nonumber", number: 5), "a = b \\nonumber")
        XCTAssertEqual(
            MarkdownEquationLabels.exportBody("\\begin{align} a&=b \\end{align}", number: 5),
            "\\begin{align} a&=b \\end{align}"
        )
    }

    func testExportBodyTagsPlainAndLayoutOnlyEnvironments() {
        // A plain equation, and a layout-only environment (which does NOT
        // self-number and gets an editor overlay number), both take the \tag.
        XCTAssertEqual(MarkdownEquationLabels.exportBody("x = 1", number: 5), "x = 1 \\tag{5}")
        XCTAssertEqual(
            MarkdownEquationLabels.exportBody("\\begin{pmatrix}1\\end{pmatrix}", number: 5),
            "\\begin{pmatrix}1\\end{pmatrix} \\tag{5}"
        )
    }

    func testLabelsNumberedInDocumentOrder() {
        let source = """
        $$
        a = b \\label{eq:first}
        $$

        text

        $$
        c = d \\label{eq:second}
        $$
        """
        let map = numbers(source)
        XCTAssertEqual(map["eq:first"], 1)
        XCTAssertEqual(map["eq:second"], 2)
    }

    func testNumberingBuildsLabelAndBlockLocationMapsInOnePass() {
        let source = """
        $$
        a = b \\label{eq:first}
        $$

        $$
        c = d
        $$

        $$
        e = f \\label{eq:third}
        $$
        """
        let document = MarkdownParser().parse(source)
        let numbering = MarkdownEquationLabels.numbering(in: document.blocks, source: source)
        let mathLocations = document.blocks
            .filter { $0.kind == .mathBlock }
            .map(\.sourceRange.location)
            .sorted()

        XCTAssertEqual(numbering.byLabel["eq:first"], 1)
        XCTAssertEqual(numbering.byLabel["eq:third"], 3)
        XCTAssertEqual(numbering.byBlockLocation[mathLocations[0]], 1)
        XCTAssertEqual(numbering.byBlockLocation[mathLocations[1]], 2)
        XCTAssertEqual(numbering.byBlockLocation[mathLocations[2]], 3)
    }

    func testBodySelfNumbersOnlyForAutoNumberingEnvironments() {
        // Auto-numbering amsmath environments and explicit \tag/\nonumber count
        // as self-numbering, so the editor suppresses its overlay (n).
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("\\begin{align} a &= b \\end{align}"))
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("\\begin{equation} x \\end{equation}"))
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("\\begin{gather} x \\end{gather}"))
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("x = 1 \\tag{*}"))
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("x = 1 \\nonumber"))
        // Starred forms explicitly suppress numbering, so the overlay is omitted too.
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("\\begin{align*} a &= b \\end{align*}"))
        XCTAssertTrue(MarkdownEquationLabels.bodySelfNumbers("\\begin{equation*} x \\end{equation*}"))
    }

    func testLayoutEnvironmentsAreNotSelfNumberingSoOverlayShows() {
        // Matrix/cases/aligned do not emit their own number, so the display block
        // must keep its overlay (n). Regression: every \begin{ was treated as
        // self-numbering, dropping the matrix's number.
        XCTAssertFalse(MarkdownEquationLabels.bodySelfNumbers("\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}"))
        XCTAssertFalse(MarkdownEquationLabels.bodySelfNumbers("\\begin{cases} 1 & x>0 \\\\ 0 & x\\le 0 \\end{cases}"))
        XCTAssertFalse(MarkdownEquationLabels.bodySelfNumbers("\\begin{bmatrix} 1 \\end{bmatrix}"))
        XCTAssertFalse(MarkdownEquationLabels.bodySelfNumbers("\\begin{aligned} a &= b \\end{aligned}"))
        XCTAssertFalse(MarkdownEquationLabels.bodySelfNumbers("\\sqrt{x^2 + y^2}"))
    }

    func testRefResolvesToNumber() {
        let map = ["eq:first": 1, "eq:second": 2]
        XCTAssertEqual(MarkdownEquationLabels.resolvedReference(latex: "\\ref{eq:second}", numbers: map), "2")
        XCTAssertEqual(MarkdownEquationLabels.resolvedReference(latex: "\\eqref{eq:first}", numbers: map), "(1)")
        XCTAssertEqual(MarkdownEquationLabels.resolvedReference(latex: "  \\ref{eq:first}  ", numbers: map), "1")
    }

    func testUnknownOrNonRefReturnsNil() {
        let map = ["eq:first": 1]
        XCTAssertNil(MarkdownEquationLabels.resolvedReference(latex: "\\ref{missing}", numbers: map))
        XCTAssertNil(MarkdownEquationLabels.resolvedReference(latex: "E=mc^2", numbers: map))
        XCTAssertNil(MarkdownEquationLabels.resolvedReference(latex: "x \\ref{eq:first} y", numbers: map))
    }

    func testClosureOverloadDefersNumbersUntilReferenceMatches() {
        var built = 0
        let provider: () -> [String: Int] = {
            built += 1
            return ["eq:first": 1]
        }
        // Non-reference math must not touch the index.
        XCTAssertNil(MarkdownEquationLabels.resolvedReference(latex: "E=mc^2", numbers: provider))
        XCTAssertEqual(built, 0)
        // A reference command resolves and builds the index exactly once.
        XCTAssertEqual(MarkdownEquationLabels.resolvedReference(latex: "\\eqref{eq:first}", numbers: provider), "(1)")
        XCTAssertEqual(built, 1)
    }

    func testInlineStylesDefersEquationAndFootnoteIndexes() throws {
        let inlineStyles = try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer+InlineStyles.swift")
        // The full-document index builds must not run unconditionally before the
        // span loop; they are routed through the lazy MarkdownInlineRenderIndexes.
        XCTAssertTrue(inlineStyles.contains("MarkdownInlineRenderIndexes(document: document)"))
        XCTAssertFalse(inlineStyles.contains("MarkdownFootnoteIndex.definitionsByLabel(in: document)"))
        XCTAssertFalse(inlineStyles.contains("MarkdownEquationLabels.numbersByLabel(in: document"))
    }

    func testExportPathsUseCombinedEquationNumbering() throws {
        // The block-dispatch switch that numbers equations lives in
        // MarkdownHTMLExporter+RenderBlocks.swift, split out of the main
        // exporter file to stay under its hotspot line-count ceiling.
        let htmlExporterRenderBlocks =
            try readSourceFile("Sources/MarkdownExport/MarkdownHTMLExporter+RenderBlocks.swift")
        let mathPreRenderer = try readSourceFile("Sources/MarkdownExport/MarkdownExportMathPreRenderer.swift")

        XCTAssertTrue(htmlExporterRenderBlocks.contains("let equationNumbering = MarkdownEquationLabels.numbering"))
        XCTAssertFalse(htmlExporterRenderBlocks.contains("numbersByBlockLocation(in: blocks)"))
        XCTAssertFalse(htmlExporterRenderBlocks.contains("numbersByLabel(in: blocks"))
        XCTAssertTrue(mathPreRenderer.contains("let equationNumbering = MarkdownEquationLabels.numbering"))
        XCTAssertFalse(mathPreRenderer.contains("numbersByBlockLocation(in: parsed.blocks)"))
        XCTAssertFalse(mathPreRenderer.contains("numbersByLabel(in: parsed.blocks"))
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
