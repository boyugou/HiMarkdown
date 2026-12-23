import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A fenced code block inside a blockquote or callout must tag its whole span
/// with one contiguous `.hiMarkdownCodeBlock` run so it draws as a single panel.
/// Applying the attribute per-line left the inter-line newlines un-attributed,
/// splitting the run into per-line panels whose borders read as horizontal
/// stripes inside the quote/callout.
final class MarkdownQuotedCodePanelTests: XCTestCase {
    private func codeBlockRunCount(_ source: String) -> Int {
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        var runs = 0
        rendered.enumerateAttribute(.hiMarkdownCodeBlock, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value is MarkdownCodeBlockBackground { runs += 1 }
        }
        return runs
    }

    func testQuotedFencedCodeIsOneContiguousPanelRun() {
        let source = "> ```swift\n> let x = 1\n> let y = 2\n> ```\nPlain"
        XCTAssertEqual(codeBlockRunCount(source), 1, "quoted code must be one contiguous code-block run (one panel)")
    }

    func testCalloutFencedCodeIsOneContiguousPanelRun() {
        let source = "> [!NOTE]\n> ```swift\n> let x = 1\n> let y = 2\n> ```\nPlain"
        XCTAssertEqual(codeBlockRunCount(source), 1, "callout code must be one contiguous code-block run (one panel)")
    }

    func testIndentedCodeInAQuoteOrCalloutIsOnePanelWithoutFormats() throws {
        for source in ["> a\n>\n>     *b*\n>\n>     c\n>\n> d", "> [!NOTE]\n> a\n>\n>     *b*\n>\n>     c\n>\n> d"] {
            XCTAssertEqual(codeBlockRunCount(source), 1, source)
            let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
            let text = source as NSString
            let font = try XCTUnwrap(rendered.attribute(
                .font, at: text.range(of: "*b*").location, effectiveRange: nil
            ) as? NSFont)
            XCTAssertTrue(font.isFixedPitch && font.pointSize > 5, source)
            XCTAssertNil(rendered.attribute(
                .hiMarkdownCodeBlock,
                at: text.range(of: "d", options: .backwards).location,
                effectiveRange: nil
            ))
        }
        // An indented line that goes on with the text above it is not code.
        XCTAssertEqual(codeBlockRunCount("> a\n>     b"), 0)
        XCTAssertEqual(codeBlockRunCount("> 1. a\n>\n>     b"), 0)
        // The line below the title of a callout goes on with it too.
        XCTAssertEqual(codeBlockRunCount("> [!NOTE]\n>     b"), 0)
        XCTAssertEqual(codeBlockRunCount("> [!NOTE]\n>\n>     b"), 1)
    }

    func testTopLevelFencedCodeStaysOnePanelRun() {
        // Guard the unchanged baseline: a plain fenced block is already one run.
        let source = "```swift\nlet x = 1\nlet y = 2\n```\nPlain"
        XCTAssertEqual(codeBlockRunCount(source), 1)
    }

    /// Characters inside a `.hiMarkdownCodeBlock` panel that still carry the
    /// `.hiMarkdownInlineCode` marker. Non-zero means the editor's inline-code
    /// badge drawer paints a per-line pill over the unified code panel, which
    /// reads as faint gray horizontal stripes across the code surface.
    private func inlineCodeCharsInsideCodePanels(_ source: String) -> Int {
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        let full = NSRange(location: 0, length: rendered.length)
        var panelRanges: [NSRange] = []
        rendered.enumerateAttribute(.hiMarkdownCodeBlock, in: full) { value, range, _ in
            if value is MarkdownCodeBlockBackground { panelRanges.append(range) }
        }
        var overlap = 0
        rendered.enumerateAttribute(.hiMarkdownInlineCode, in: full) { value, range, _ in
            guard value != nil else { return }
            for panel in panelRanges { overlap += NSIntersectionRange(range, panel).length }
        }
        return overlap
    }

    // The fence body of a quoted/callout code block parses as a multi-line
    // inline-code span (the ``` are inline-code delimiters, since the quote /
    // alert body is inline-parsed). A code panel already draws the code surface,
    // so that leaked `.hiMarkdownInlineCode` must be stripped from the panel span
    // — otherwise its per-line pills stripe the panel. Independent of nesting
    // depth: a code panel and inline code must never coexist.

    func testQuotedFencedCodeCarriesNoInlineCodePillInsidePanel() {
        let source = "> ```swift\n> let x = 1\n> let y = 2\n> ```\nPlain"
        XCTAssertEqual(
            inlineCodeCharsInsideCodePanels(source),
            0,
            "quoted code panel must carry no inline-code pill (stripe source)"
        )
    }

    func testCalloutFencedCodeCarriesNoInlineCodePillInsidePanel() {
        let source = "> [!NOTE]\n> ```swift\n> let x = 1\n> let y = 2\n> ```\nPlain"
        XCTAssertEqual(
            inlineCodeCharsInsideCodePanels(source),
            0,
            "callout code panel must carry no inline-code pill (stripe source)"
        )
    }

    func testCalloutListThenFencedCodeCarriesNoInlineCodePillInsidePanel() {
        // The showcase section-6 shape: a bullet with inline math, then a fence
        // at the callout-body level.
        let source = """
        > [!IMPORTANT]
        > This callout embeds constructs:
        >
        > - a bullet with inline math $x$
        >
        > ```python
        > def inside_a_callout():
        >     return "code lives inside the quote"
        > ```
        >
        > Final body line.
        """
        XCTAssertEqual(
            inlineCodeCharsInsideCodePanels(source),
            0,
            "callout list-then-code panel must carry no inline-code pill"
        )
    }

    func testDeepNestedFencedCodeCarriesNoInlineCodePillInsidePanel() {
        // Three levels: quote > list item > fence indented under the item.
        let source = """
        > - a bullet with inline math $x$
        >   ```python
        >   def f():
        >       return 1
        >   ```
        > Plain body line.
        """
        XCTAssertEqual(
            inlineCodeCharsInsideCodePanels(source),
            0,
            "deep-nested code panel must carry no inline-code pill"
        )
    }

    /// The characters that are drawn, with every line ending.
    private func shownText(_ source: String) -> String {
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        var shown = ""
        rendered.enumerateAttributes(in: NSRange(location: 0, length: rendered.length)) { attributes, range, _ in
            let text = (rendered.string as NSString).substring(with: range)
            let size = (attributes[.font] as? NSFont)?.pointSize ?? 0
            let isHidden = size < 2 || attributes[.foregroundColor] as? NSColor == .clear
            shown += isHidden ? text.filter { $0 == "\n" } : text
        }
        return shown
    }

    func testQuotedCodeShowsAllItsCharactersAndNoQuoteMarker() {
        let bodies = [
            "let a = 1",
            "a **b** _c_ $x$ [l](u) `d` <u>e</u> :smile: ==f== ~~g~~ https://example.com #tag",
            "# head\n- [ ] item\n- item\n1. two\n[!NOTE]",
            "| a | b |\n| - | - |\n| 1 | 2 |",
            "x ``` y\nz **b**",
            "\n    indented"
        ]
        for fence in ["```", "~~~", "```swift", "~~~~"] {
            for prefix in ["> ", "> > ", ">"] {
                // The space after a quote marker belongs to the marker.
                for body in bodies where prefix != ">" || !body.contains("\n ") {
                    let closing = String(fence.prefix { $0 == "`" || $0 == "~" })
                    let lines = [fence] + body.components(separatedBy: "\n") + [closing]
                    let quote = lines.map { prefix + $0 }.joined(separator: "\n")
                    XCTAssertEqual(shownText(quote + "\n"), "\n" + body + "\n\n", quote)
                    let alert = "> [!NOTE]\n" + quote.replacingOccurrences(of: "> > ", with: "> ")
                    XCTAssertEqual(shownText(alert + "\n").suffix(body.count + 3), "\n" + body + "\n\n", alert)
                }
            }
        }
    }

    func testQuotedCodeCarriesNoDrawingsOrLinks() {
        let code = "$x$ :smile: [l](u) ==f== <kbd>k</kbd> **[a](b)**"
        for source in ["> ~~~\n> \(code)\n> ~~~", "> [!TIP]\n> ~~~\n> \(code)\n> ~~~"] {
            let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
            let range = (source as NSString).range(of: code)
            var keys: Set<String> = []
            rendered.enumerateAttributes(in: range) { attributes, _, _ in
                keys.formUnion(attributes.keys.map(\.rawValue))
            }
            XCTAssertEqual(keys, [
                NSAttributedString.Key.font, .foregroundColor, .paragraphStyle, .hiMarkdownCodeBlock, .spellingState
            ].reduce(into: []) { $0.insert($1.rawValue) }, source)
        }
    }

    func testProseInlineCodeOutsideAnyPanelIsPreserved() {
        // The strip is scoped to code panels: real inline code in prose keeps its
        // pill so it still renders as inline code.
        let source = "Some prose with `inline code` and more text.\n\n> A quote with `also inline`."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        var runs = 0
        rendered.enumerateAttribute(.hiMarkdownInlineCode, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { runs += 1 }
        }
        XCTAssertEqual(runs, 2, "prose inline code must keep its badge marker")
    }
}
