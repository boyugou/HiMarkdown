import WebKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// A page that is wider than a phone is shown smaller as a whole, so one wide
/// table would make all of the text around it hard to read.
@MainActor
final class MarkdownExportScreenLayoutTests: XCTestCase {
    private static let phoneWidth: CGFloat = 390

    private let wideTable = """
    | \((1...12).map { "Heading \($0)" }.joined(separator: " | ")) |
    |\(String(repeating: " --- |", count: 12))
    | \((1...12).map { "Value \($0)" }.joined(separator: " | ")) |
    """

    func testWideContentLeavesThePageAsWideAsThePhone() async throws {
        let long = (0..<40).map { "x_{\($0)}" }.joined(separator: " + ")
        for (name, source, scrollingBox) in [
            ("table", wideTable, ".table-scroll"),
            (
                "table in a quote",
                wideTable.split(separator: "\n").map { "> " + $0 }.joined(separator: "\n"),
                ".table-scroll"
            ),
            ("right-to-left table", wideTable.replacingOccurrences(of: "Heading 1 ", with: "שלום "), ".table-scroll"),
            (
                "table in a list",
                "- Item\n\n" + wideTable.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n"),
                ".table-scroll"
            ),
            ("formula", "$$\n\(long)\n$$", ".math-block"),
            ("numbered formula", "$$\n\(long) \\tag{1}\n$$", ".math-block"),
            ("address", "See https://example.com/" + String(repeating: "long", count: 40) + " for more.", nil),
        ] as [(String, String, String?)] {
            let page = try await load(source)
            let width = try await number("document.documentElement.scrollWidth", in: page)
            XCTAssertEqual(width, Self.phoneWidth, name)
            guard let scrollingBox else { continue }
            let hidden = "(() => { const box = document.querySelector('\(scrollingBox)'); return box.scrollWidth - box.clientWidth; })()"
            let toScroll = try await number(hidden, in: page)
            XCTAssertGreaterThan(toScroll, 100, "\(name): the rest of it can be scrolled to")
        }
    }

    func testANarrowTableHasNoScrollBarAndKeepsItsPlace() async throws {
        let table = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let measure = """
        (() => {
          const [box, table] = ['.table-scroll', 'table'].map(name => document.querySelector(name));
          const [outer, inner] = [box, table].map(element => element.getBoundingClientRect());
          return [box.scrollWidth - box.clientWidth, box.scrollHeight - box.clientHeight,
                  inner.left - outer.left, outer.right - inner.right];
        })()
        """
        for (source, side) in [(table, 2), (table.replacingOccurrences(of: "A", with: "א"), 3)] {
            let result = try await load("Before.\n\n\(source)\n\nAfter.").evaluateJavaScript(measure)
            let values = try XCTUnwrap(result as? [Double])
            XCTAssertEqual(values[0], 0, "nothing to scroll sideways")
            XCTAssertEqual(values[1], 0, "nothing to scroll down")
            XCTAssertEqual(values[side], 0, accuracy: 1, "the table stands where its text starts")
            XCTAssertGreaterThan(values[5 - side], 100)
        }
    }

    func testAPageIsLaidOutLikeTheEditor() async throws {
        let source = """
        - Bullet

        1. Number

        - [ ] Task

        - ```
          code
          ```

        <details>
        <summary>More</summary>
        </details>

        <p>Below</p>
        """
        let measure = """
        (() => {
          const start = word => {
            const texts = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
            while (texts.nextNode()) {
              const place = texts.currentNode.data.indexOf(word);
              if (place < 0) { continue; }
              const range = document.createRange();
              range.setStart(texts.currentNode, place);
              range.setEnd(texts.currentNode, place + word.length);
              return range.getBoundingClientRect();
            }
          };
          const code = document.querySelector('li > pre').getBoundingClientRect();
          const item = document.querySelector('li:has(> pre)').getBoundingClientRect();
          const details = document.querySelector('details').getBoundingClientRect();
          return [start('Bullet').left, start('Number').left, start('Task').left, code.left,
                  code.top - item.top, start('Below').top - details.bottom];
        })()
        """
        let result = try await load(source).evaluateJavaScript(measure)
        let values = try XCTUnwrap(result as? [Double])
        for (value, name) in zip(values[1...3], ["number", "task", "code"]) {
            XCTAssertEqual(value, values[0], accuracy: 1, "\(name): the text of all lists starts at the same place")
        }
        XCTAssertGreaterThan(values[4], 15, "the bullet has a line above the code")
        XCTAssertGreaterThan(values[5], 8, "text below a disclosure keeps its distance")
    }

    func testOnlyAStyledPagePutsATableInABox() {
        let box = "class=\"table-scroll\""
        XCTAssertTrue(MarkdownHTMLExporter.htmlDocument(from: wideTable, title: nil).contains(box))
        let bare = MarkdownHTMLExporter.htmlDocument(from: wideTable, title: nil, includeDefaultStyles: false)
        XCTAssertFalse(bare.contains(box))
        XCTAssertFalse(
            MarkdownHTMLExporter.htmlBody(from: wideTable).contains(box),
            "this is what Copy puts on the clipboard"
        )
    }

    private func load(_ source: String) async throws -> WKWebView {
        let html = MarkdownExportMathPreRenderer.substitutingMath(
            in: MarkdownHTMLExporter.htmlDocument(from: source, title: nil), source: source, syntaxOptions: .default
        )
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: Self.phoneWidth, height: 700))
        page.loadHTMLString(html, baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while page.isLoading {
            guard ContinuousClock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(10))
        }
        return page
    }

    private func number(_ script: String, in page: WKWebView) async throws -> Double {
        let result = try await page.evaluateJavaScript(script)
        return try XCTUnwrap(result as? Double)
    }
}
