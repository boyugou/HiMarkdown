import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownInlineSpanExtensionsTests: XCTestCase {
    func testInlineMathParsesBasicExpression() {
        let source = "Energy: $E=mc^2$ end"
        let document = MarkdownParser().parse(source)
        let math = document.spans.filter { $0.kind == .inlineMath }
        XCTAssertEqual(math.count, 1)
        XCTAssertEqual(math[0].sourceRange, NSRange(location: 8, length: 8))
        XCTAssertEqual(math[0].contentRange, NSRange(location: 9, length: 6))
        XCTAssertEqual(math[0].openingMarkupRange, NSRange(location: 8, length: 1))
        XCTAssertEqual(math[0].closingMarkupRange, NSRange(location: 15, length: 1))
    }

    func testInlineDisplayMathPrefersDoubleDollarDelimiters() {
        let source = "Display $$E=mc^2$$ inline"
        let document = MarkdownParser().parse(source)
        let math = document.spans.filter { $0.kind == .inlineMath }

        XCTAssertEqual(math.count, 1)
        XCTAssertEqual(math[0].sourceRange, NSRange(location: 8, length: 10))
        XCTAssertEqual(math[0].contentRange, NSRange(location: 10, length: 6))
        XCTAssertEqual(math[0].openingMarkupRange, NSRange(location: 8, length: 2))
        XCTAssertEqual(math[0].closingMarkupRange, NSRange(location: 16, length: 2))
    }

    func testInlineMathRejectsCurrencyWithLeadingDigit() {
        let source = "Cost is $100 today"
        let document = MarkdownParser().parse(source)
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
    }

    func testInlineMathRejectsTrailingDigitAdjacent() {
        let source = "Pay 100$ now"
        let document = MarkdownParser().parse(source)
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
    }

    func testDoubleDollarAfterDigitIsMathNotCurrency() {
        // `$$` is never currency, so the digit guard must not suppress it.
        let source = "5$$x$$"
        let document = MarkdownParser().parse(source)
        let math = document.spans.filter { $0.kind == .inlineMath }
        XCTAssertEqual(math.count, 1)
        XCTAssertEqual(math[0].contentRange, NSRange(location: 3, length: 1))
    }

    func testEmphasisPartiallyOverlappingInlineMathIsDropped() {
        // The `*` inside `$a*b$` is not an emphasis delimiter; an emphasis span
        // pairing it with the `*` outside partially overlaps the math span and
        // must be dropped so math wins.
        let source = "$a*b$ c*d"
        let document = MarkdownParser().parse(source)
        XCTAssertEqual(document.spans.filter { $0.kind == .inlineMath }.count, 1)
        XCTAssertFalse(
            document.spans.contains { $0.kind == .emphasis || $0.kind == .strong },
            "no emphasis span should overlap the math span"
        )
    }

    func testEscapedInnerDelimiterEmitsExactlyOneStrongSpan() {
        // The run pairer must not re-emit the span the regex pass already
        // produced: an escaped `\*` in the content is literal, not an inner
        // delimiter that would have blocked the regex.
        let document = MarkdownParser().parse("**a\\*b**")
        XCTAssertEqual(document.spans.filter { $0.kind == .strong }.count, 1)
    }

    func testEmphasisStraddlingALinkBoundaryIsDropped() {
        // The `*` inside the link text must not pair with the `*` outside:
        // CommonMark resolves the bracket structure first, leaving both `*`
        // literal. Concealing the in-link `*` as emphasis markup hid a
        // character the export renders.
        let source = "*em [link*](http://x) tail"
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(document.spans.contains { if case .link = $0.kind { return true }; return false })
        XCTAssertFalse(document.spans.contains { $0.kind == .emphasis || $0.kind == .strong })
    }

    func testEmphasisFullyContainingALinkIsKept() {
        // The contained link drops from the primary list (containment dedup)
        // and restyles through the nested-link channel; the emphasis must not
        // be removed by the link-precedence filter.
        let source = "*a [b](http://x) c*"
        let parser = MarkdownParser()
        let document = parser.parse(source)
        XCTAssertTrue(document.spans.contains { $0.kind == .emphasis })
        let nested = parser.nestedLinkSpans(source, blocks: document.blocks)
        XCTAssertTrue(nested.contains { if case .link = $0.kind { return true }; return false })
    }

    func testStrikethroughInsideLinkTextIsKept() {
        let source = "[a ~~b~~ c](http://x)"
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(document.spans.contains { $0.kind == .strikethrough })
    }

    func testSuperscriptStraddlingInlineMathIsDropped() {
        // The `^` inside `$a^b$` is math content, not a superscript delimiter;
        // a span pairing it with the `^` outside straddles the math boundary.
        let document = MarkdownParser().parse("$a^b$c^d")
        XCTAssertEqual(document.spans.filter { $0.kind == .inlineMath }.count, 1)
        XCTAssertFalse(document.spans.contains { $0.kind == .superscriptText })
    }

    func testSubscriptStraddlingCodeSpanIsDropped() {
        let document = MarkdownParser().parse("`x~y`z~w")
        XCTAssertEqual(document.spans.filter { $0.kind == .code }.count, 1)
        XCTAssertFalse(document.spans.contains { $0.kind == .subscriptText })
    }

    func testHighlightStraddlingInlineMathIsDropped() {
        let document = MarkdownParser().parse("==hi== $a==b$ c==d")
        XCTAssertEqual(document.spans.filter { $0.kind == .inlineMath }.count, 1)
        XCTAssertEqual(
            document.spans.filter { $0.kind == .highlight }.count, 1,
            "only the standalone ==hi== survives; the math-straddling pair is dropped"
        )
    }

    func testHighlightFullyContainingCodeSpanIsKept() {
        let document = MarkdownParser().parse("==a `b` c==")
        XCTAssertTrue(document.spans.contains { $0.kind == .highlight })
        XCTAssertTrue(document.spans.contains { $0.kind == .code })
    }

    func testInlineMathRejectsBoundaryWhitespace() {
        // Opening `$` followed by whitespace, or closing `$` preceded by
        // whitespace, must not form a math span — otherwise prose like
        // `the $5 and $x$` mis-opens math at `$5`.
        XCTAssertFalse(MarkdownParser().parse("$ x$").spans.contains { $0.kind == .inlineMath })
        XCTAssertFalse(MarkdownParser().parse("$x $").spans.contains { $0.kind == .inlineMath })
        let mixed = MarkdownParser().parse("the $5 and $x$")
        let mathSpans = mixed.spans.filter { $0.kind == .inlineMath }
        XCTAssertEqual(mathSpans.count, 1)
        XCTAssertEqual((("the $5 and $x$") as NSString).substring(with: mathSpans[0].sourceRange), "$x$")
    }

    func testInlineMathRejectsEscapedDollar() {
        let source = "Literal \\$x$ here"
        let document = MarkdownParser().parse(source)
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
    }

    func testSubscriptSpanParsed() {
        let source = "H~2~O"
        let document = MarkdownParser().parse(source)
        let subs = document.spans.filter { $0.kind == .subscriptText }
        XCTAssertEqual(subs.count, 1)
        XCTAssertEqual(subs[0].sourceRange, NSRange(location: 1, length: 3))
        XCTAssertEqual(subs[0].contentRange, NSRange(location: 2, length: 1))
    }

    func testSuperscriptSpanParsed() {
        let source = "X^2^"
        let document = MarkdownParser().parse(source)
        let sups = document.spans.filter { $0.kind == .superscriptText }
        XCTAssertEqual(sups.count, 1)
        XCTAssertEqual(sups[0].sourceRange, NSRange(location: 1, length: 3))
        XCTAssertEqual(sups[0].contentRange, NSRange(location: 2, length: 1))
    }

    func testHTMLUnderlineParsed() {
        let source = "say <u>hello</u> world"
        let document = MarkdownParser().parse(source)
        let unders = document.spans.filter { $0.kind == .htmlUnderline }
        XCTAssertEqual(unders.count, 1)
        XCTAssertEqual(unders[0].sourceRange, NSRange(location: 4, length: 12))
        XCTAssertEqual(unders[0].contentRange, NSRange(location: 7, length: 5))
    }

    func testAnInlineTagEndsInItsOwnParagraph() {
        func tags(_ source: String) -> [String] {
            MarkdownParser().parse(source).spans.compactMap { span in
                switch span.kind {
                case .htmlInlineTag, .htmlUnderline, .ruby: (source as NSString).substring(with: span.sourceRange)
                default: nil
                }
            }
        }
        for (open, close) in [("<kbd>", "</kbd>"), ("<u>", "</u>"), ("<ruby>", "<rt>r</rt></ruby>")] {
            let whole = "\(open)B\(close)"
            for gap in ["\n\n", "\r\n\r\n", "\n\n```\ncode\n```\n\n", "\n# Heading\n", "\n- item\n"] {
                XCTAssertEqual(tags("An \(open)A and\(gap)a \(whole) here"), [whole], gap)
            }
            XCTAssertEqual(tags("- \(open)A\n- B\(close)"), [])
            // Wrapped lines belong to one paragraph.
            XCTAssertEqual(tags("An \(open)A\nB\(close) here"), ["\(open)A\nB\(close)"])
            XCTAssertEqual(tags("> An \(open)A\n> B\(close) here"), ["\(open)A\n> B\(close)"])
        }
    }

    func testHTMLInlineTagParsed() {
        let source = "Press <kbd>S</kbd> now"
        let document = MarkdownParser().parse(source)
        let tags = document.spans.filter { $0.kind == .htmlInlineTag(tag: "kbd") }
        XCTAssertEqual(tags.count, 1)
        XCTAssertEqual(tags[0].sourceRange, NSRange(location: 6, length: 12))
        XCTAssertEqual(tags[0].contentRange, NSRange(location: 11, length: 1))
        XCTAssertEqual(tags[0].openingMarkupRange, NSRange(location: 6, length: 5))
        XCTAssertEqual(tags[0].closingMarkupRange, NSRange(location: 12, length: 6))
    }

    func testHTMLInlineTagLowercasesTagName() {
        let document = MarkdownParser().parse("<MARK>x</MARK>")
        XCTAssertTrue(document.spans.contains { $0.kind == .htmlInlineTag(tag: "mark") })
    }

    func testHTMLInlineTagRejectsUnknownElement() {
        let document = MarkdownParser().parse("<script>alert(1)</script>")
        XCTAssertFalse(document.spans.contains {
            if case .htmlInlineTag = $0.kind { return true }
            return false
        })
    }

    func testHTMLInlineTagRejectsEscaped() {
        let document = MarkdownParser().parse("\\<kbd>x</kbd>")
        XCTAssertFalse(document.spans.contains {
            if case .htmlInlineTag = $0.kind { return true }
            return false
        })
    }

    func testRubyParsed() {
        let source = "read <ruby>漢<rt>かん</rt></ruby> now"
        let document = MarkdownParser().parse(source)
        let ns = source as NSString
        let ruby = document.spans.filter {
            if case .ruby = $0.kind { return true }
            return false
        }
        XCTAssertEqual(ruby.count, 1)
        guard case let .ruby(reading) = ruby[0].kind else { return XCTFail("not a ruby span") }
        XCTAssertEqual(reading, "かん")
        XCTAssertEqual(ns.substring(with: ruby[0].contentRange), "漢")
        XCTAssertEqual(ns.substring(with: ruby[0].sourceRange), "<ruby>漢<rt>かん</rt></ruby>")
    }

    func testRubyRejectsEscaped() {
        let document = MarkdownParser().parse("\\<ruby>漢<rt>かん</rt></ruby>")
        XCTAssertFalse(document.spans.contains {
            if case .ruby = $0.kind { return true }
            return false
        })
    }

    func testRubyRejectsNestedAngleBracketInBase() {
        // BASE is `[^<]+`, so a stray tag inside the base must not be swallowed
        // into a single ruby span.
        let document = MarkdownParser().parse("<ruby>a<b<rt>c</rt></ruby>")
        XCTAssertFalse(document.spans.contains {
            if case .ruby = $0.kind { return true }
            return false
        })
    }

    func testDoubleTildeStillStrikethrough() {
        let source = "this is ~~gone~~ now"
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(document.spans.contains { $0.kind == .strikethrough })
        XCTAssertFalse(document.spans.contains { $0.kind == .subscriptText })
    }
}
