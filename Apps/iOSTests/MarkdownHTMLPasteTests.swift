import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Verifies the iOS HTML-paste glue: a web/rich HTML pasteboard flavor is
/// converted to Markdown (keeping tables, links, and emphasis) before it lands
/// in the source, and falls back to literal text inside a code block. The
/// conversion itself is covered exhaustively by the shared `HTMLToMarkdown`
/// suite; these tests guard the controller wiring (block separation, code-block
/// fallback, source fidelity through the programmatic-edit path).
@MainActor
final class MarkdownHTMLPasteTests: XCTestCase {
    private func makeController(source: String, caret: Int) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        controller.textView.selectedRange = NSRange(location: caret, length: 0)
        return controller
    }

    private func pasteHTML(_ html: String, into controller: MarkdownEditorController, plain: String? = nil) {
        var item: [String: Any] = ["public.html": Data(html.utf8)]
        item["public.utf8-plain-text"] = plain
        UIPasteboard.general.items = [item]
        controller.textView.paste(nil)
    }

    func testPasteHTMLTableInsertsAMarkdownPipeTable() {
        let controller = makeController(source: "", caret: 0)
        pasteHTML("<table><tr><th>Name</th><th>Age</th></tr><tr><td>Al</td><td>30</td></tr></table>", into: controller)
        let source = controller.source
        XCTAssertTrue(source.contains("| Name | Age |"), "expected a header row; got \(source.debugDescription)")
        XCTAssertTrue(source.contains("---"), "expected a delimiter row; got \(source.debugDescription)")
        XCTAssertTrue(source.contains("| Al"), "expected a body row; got \(source.debugDescription)")
    }

    func testPasteHTMLFormattedRunConvertsEmphasisAndLinks() {
        let controller = makeController(source: "", caret: 0)
        pasteHTML("<p>Some <strong>bold</strong> and a <a href=\"https://example.com\">link</a>.</p>", into: controller)
        let source = controller.source
        XCTAssertTrue(source.contains("**bold**"), "expected converted strong; got \(source.debugDescription)")
        XCTAssertTrue(
            source.contains("[link](https://example.com)"),
            "expected converted link; got \(source.debugDescription)"
        )
    }

    func testPasteHTMLTableMidParagraphGetsStandaloneSeparation() {
        // Caret after "intro" (no trailing newline): the table must be pushed
        // onto its own line so the header isn't folded into the prose.
        let controller = makeController(source: "intro", caret: 5)
        pasteHTML("<table><tr><th>A</th></tr><tr><td>1</td></tr></table>", into: controller)
        let source = controller.source
        XCTAssertTrue(
            source.hasPrefix("intro\n|"),
            "table should start on its own line; got \(source.debugDescription)"
        )
        XCTAssertTrue(
            source.hasSuffix("\n"),
            "block should close with a trailing newline; got \(source.debugDescription)"
        )
    }

    func testPasteHTMLInsideCodeBlockFallsBackToLiteralText() {
        // Caret inside a fenced code block: markup is literal there, so the
        // plain-text flavor is inserted verbatim, not a Markdown rendering.
        let source = "```\n\n```\n"
        let controller = makeController(source: source, caret: 4) // on the blank line inside the fence
        pasteHTML("<b>literal</b>", into: controller, plain: "<b>literal</b>")
        XCTAssertTrue(
            controller.source.contains("<b>literal</b>"),
            "inside a code block the literal text should land, not bold; got \(controller.source.debugDescription)"
        )
        XCTAssertFalse(
            controller.source.contains("**literal**"),
            "conversion must not run inside a code block"
        )
    }

    func testNativePasteRecognizesQuotedSpreadsheetAndKeepsItsRowsInCRLFSource() {
        let controller = makeController(source: "left right\r\nend", caret: 4)
        UIPasteboard.general.string = "Key\tNotes\r\n一\t\"a\r\nb\""
        controller.textView.paste(nil)
        XCTAssertEqual(
            controller.source,
            "left\r\n| Key | Notes |\r\n| --- | --- |\r\n| 一 | a<br>b |\r\n\r\n right\r\nend"
        )
    }

    func testSpreadsheetPastePreservesDelimitersWhenAnotherViewOwnsTheKeyboard() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        let field = UITextField()
        window.rootViewController = host
        host.view.addSubview(field)
        window.makeKeyAndVisible()
        defer {
            field.resignFirstResponder()
            window.isHidden = true
            previous?.makeKey()
        }
        XCTAssertTrue(field.becomeFirstResponder())
        try await Task.sleep(for: .milliseconds(100))

        let controller = makeController(source: "", caret: 0)
        var published = [String]()
        controller.onSourceChange = { published.append($0) }
        UIPasteboard.general.string = "Name\tAge\nAl\t30"
        controller.textView.paste(nil)
        let expected = "| Name | Age |\n| --- | --- |\n| Al | 30 |\n"
        XCTAssertEqual(controller.source, expected)
        XCTAssertEqual(published, [expected])
    }

    func testExplicitSpreadsheetFlavorCanPasteASingleRowAndCodeReceivesItsLiteralText() {
        let tsvID = "public.utf8-tab-separated-values-text"
        for (original, location, expected) in [("", 0, "| A | B |\n| --- | --- |\n"), ("Use `x`.", 5, "Use `A\tBx`.")] {
            let controller = makeController(source: original, caret: location)
            UIPasteboard.general.items = [[tsvID: Data("A\tB".utf8)]]
            controller.textView.paste(nil)
            XCTAssertEqual(controller.source, expected)
        }
    }

    func testPastePrefersTSVToGenericHTMLButKeepsRealHTMLTableFormatting() {
        let controller = makeController(source: "", caret: 0)
        let board = UIPasteboard.general
        board.items = [[
            "public.html": Data("<!-- <table> --><p>Flattened</p>".utf8),
            "public.utf8-plain-text": "A\tB\n1\t2"
        ]]
        controller.textView.paste(nil)
        XCTAssertTrue(controller.source.contains("| 1 | 2 |"), controller.source)
        controller.source = ""
        board.items = [[
            "public.html": Data(
                "<table><tr><th>A</th><th>B</th></tr><tr><td><b>One</b><br>Two &lt;BR /&gt;</td><td>Z</td></tr></table>"
                    .utf8
            ),
            "public.utf8-plain-text": "A\tB\n1\t2"
        ]]
        controller.textView.paste(nil)
        XCTAssertTrue(controller.source.contains("| **One**<br>Two \\<BR /> | Z |"), controller.source)
    }

    func testAnAddressPastedOverWordsLinksThem() throws {
        let address = "https://example.com/map"
        let text: (UIPasteboard) -> Void = { $0.string = address }
        let link: (UIPasteboard) throws -> Void = { $0.url = try XCTUnwrap(URL(string: address)) }
        func pasted(over words: String, in source: String, _ fill: (UIPasteboard) throws -> Void) throws -> String {
            let board = UIPasteboard.withUniqueName()
            defer { UIPasteboard.remove(withName: board.name) }
            try fill(board)
            let controller = makeController(source: source, caret: 0)
            controller.textView.selectedRange = (source as NSString).range(of: words)
            XCTAssertTrue(controller.paste(from: board))
            return controller.source
        }
        for fill in [text, link] as [(UIPasteboard) throws -> Void] {
            XCTAssertEqual(
                try pasted(over: "the map", in: "See the map here.", fill), "See [the map](\(address)) here."
            )
            XCTAssertEqual(
                try pasted(over: "map", in: "See [the map](https://example.com/old).", fill),
                "See [the map](\(address))."
            )
        }
        XCTAssertEqual(
            try pasted(over: "old", in: "Run `open old` now", text), "Run `open \(address)` now", "Code takes the text"
        )
        XCTAssertEqual(try pasted(over: "map", in: "See the map") { $0.string = "chart" }, "See the chart")
    }

    func testPasteHTMLSourceFidelityHolds() {
        // The inserted Markdown must be exactly what textStorage carries (no
        // presentation characters leak into the source).
        let controller = makeController(source: "", caret: 0)
        pasteHTML("<h2>Title</h2>", into: controller)
        XCTAssertEqual(controller.textView.textStorage.string, controller.source)
        XCTAssertTrue(controller.source.contains("## Title"))
    }
}
