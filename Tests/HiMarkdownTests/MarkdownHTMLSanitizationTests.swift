import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Exported HTML runs in the app's WebKit (PNG/PDF/print) and is shared as a
/// file, so dangerous URL schemes and HTML attributes must be neutralized.
/// These cover the standard bypass vectors (case, whitespace/control chars,
/// numeric/named entity smuggling) as well as the legitimate cases that must
/// keep working.
final class MarkdownHTMLSanitizationTests: XCTestCase {
    private func html(_ source: String) -> String { MarkdownHTMLExporter.htmlBody(from: source) }

    // MARK: Dangerous link/image schemes → "#"

    func testBlocksJavascriptLink() {
        XCTAssertTrue(html("[x](javascript:alert(1))").contains("href=\"#\""))
        XCTAssertFalse(html("[x](javascript:alert(1))").lowercased().contains("javascript:"))
    }

    func testBlocksCaseVariantScheme() {
        XCTAssertFalse(html("[x](JaVaScRiPt:alert(1))").lowercased().contains("javascript:"))
    }

    func testBlocksWhitespaceAndControlPrefixedScheme() {
        XCTAssertFalse(html("[x](\tjavascript:alert(1))").lowercased().contains("javascript:"))
        XCTAssertFalse(html("[x](\u{0001}javascript:alert(1))").lowercased().contains("javascript:"))
        XCTAssertFalse(html("[x](java\tscript:alert(1))").lowercased().contains("javascript:"))
    }

    func testBlocksEntitySmuggledScheme() {
        // &#106; = 'j', decoded by browsers inside attribute values.
        XCTAssertFalse(html("[x](&#106;avascript:alert(1))").lowercased().contains("href=\"javascript"))
        XCTAssertFalse(html("[x](&#x6a;avascript:alert(1))").lowercased().contains("href=\"javascript"))
    }

    func testBlocksNamedWhitespaceEntitySmuggledScheme() {
        // &Tab; / &NewLine; decode to whitespace browsers strip from the scheme,
        // mirroring the numeric &#9; / &#10; forms.
        XCTAssertFalse(html("[x](java&Tab;script:alert(1))").lowercased().contains("javascript:alert"))
        XCTAssertFalse(html("[x](java&NewLine;script:alert(1))").lowercased().contains("javascript:alert"))
        XCTAssertFalse(html("[x](&colon;)").contains("href=\"javascript"))
    }

    func testBlocksJavascriptAutolink() {
        // The angle-bracket autolink form `<scheme:...>` is a distinct parse path
        // from the `[x](...)` destination form; its dangerous scheme must also be
        // neutralized to href="#", leaving the text inert.
        let out = html("<javascript:alert(1)>")
        XCTAssertTrue(out.contains("href=\"#\""), out)
        XCTAssertFalse(out.lowercased().contains("href=\"javascript"), out)
    }

    func testBlocksJavascriptWikilink() {
        // Wikilink hrefs must be sanitized like ordinary links; wikilinkHref only
        // appends `.html`, so `javascript:` would otherwise survive.
        let out = html("[[javascript:alert(1)]]")
        XCTAssertFalse(out.lowercased().contains("href=\"javascript"))
        XCTAssertTrue(out.contains("class=\"wikilink\""), "it is still rendered as a wikilink")
    }

    func testAllowsOrdinaryWikilink() {
        // A normal page reference still produces a usable relative href.
        XCTAssertTrue(html("[[Some Page]]").contains("class=\"wikilink\""))
        XCTAssertFalse(html("[[Some Page]]").contains("href=\"#\""))
    }

    func testBlocksVbscriptAndDataHTML() {
        XCTAssertFalse(html("[x](vbscript:msgbox(1))").lowercased().contains("vbscript:"))
        XCTAssertFalse(html("[x](data:text/html,<script>alert(1)</script>)").contains("data:text/html"))
    }

    func testBlocksJavascriptImageSource() {
        XCTAssertFalse(html("![x](javascript:alert(1))").lowercased().contains("src=\"javascript"))
    }

    // MARK: Legitimate URLs preserved

    func testAllowsHTTPAndRelativeAndAnchor() {
        XCTAssertTrue(html("[x](https://example.com/a?b=1)").contains("href=\"https://example.com/a?b=1\""))
        XCTAssertTrue(html("[x](./page.html)").contains("href=\"./page.html\""))
        XCTAssertTrue(html("[x](#section)").contains("href=\"#section\""))
        XCTAssertTrue(html("[x](mailto:a@b.com)").contains("href=\"mailto:a@b.com\""))
    }

    func testAllowsImageDataURL() {
        let dataURL = "data:image/png;base64,iVBORw0KGgo="
        XCTAssertTrue(html("![x](\(dataURL))").contains(dataURL))
    }

    // MARK: Raw HTML block attribute stripping

    func testStripsEventHandlerFromHTMLBlock() {
        let out = html("<img src=x onerror=alert(1)>")
        XCTAssertFalse(out.lowercased().contains("onerror"))
    }

    func testStripsPingBeaconAttribute() {
        // `ping` fires a background beacon to an arbitrary URL on click, leaking
        // the reader of the shared HTML; strip it. A `data-ping` is unrelated and
        // must survive.
        let out = html("<p><a href=\"#\" ping=\"https://evil.example/track\">x</a></p>")
        XCTAssertFalse(out.lowercased().contains("ping=\""), "ping beacon must be stripped")
        XCTAssertFalse(out.contains("evil.example"))
        let kept = html("<p><a href=\"#\" data-ping=\"keep\">x</a></p>")
        XCTAssertTrue(kept.contains("data-ping=\"keep\""), "data-ping is unrelated and must be preserved")
    }

    func testStripsHandlerWithNoSpaceAfterQuotedValue() {
        // After a quoted attribute value the closing quote is itself an attribute
        // boundary, so `<p title="x"onmouseover=…>` is a real handler with no
        // whitespace before it. It must be stripped while the quoted value it
        // follows stays intact.
        let p = html("<p title=\"x\"onmouseover=alert(1)>x</p>")
        XCTAssertFalse(p.lowercased().contains("onmouseover"), "quote-boundary handler must be stripped")
        XCTAssertTrue(p.contains("title=\"x\""), "the preceding quoted attribute is preserved intact")
        let single = html("<img alt='a'onerror=alert(1) src=x>")
        XCTAssertFalse(single.lowercased().contains("onerror"))
        XCTAssertTrue(single.contains("alt='a'"))
    }

    func testKeepsOrdinaryAttributesIntact() {
        let out = html("<p title=\"keep me\" class=\"c\">x</p>")
        XCTAssertTrue(out.contains("title=\"keep me\""))
        XCTAssertTrue(out.contains("class=\"c\""))
    }

    func testStripsCaseVariantEventHandler() {
        XCTAssertFalse(html("<p ONERROR=alert(1)>x</p>").lowercased().contains("onerror"))
        XCTAssertFalse(html("<p oNcLiCk=alert(1)>x</p>").lowercased().contains("onclick"))
    }

    func testEscapesSVGAndMathTags() {
        // svg/math aren't allow-listed (they can carry onload/xlink script
        // vectors), so they're escaped to literal text rather than emitted as
        // live tags. The escaped form may still contain the handler *as text*
        // (`&lt;svg onload=…&gt;`), which is inert — what matters is no live tag.
        let svg = html("<svg onload=alert(1)></svg>")
        XCTAssertFalse(svg.contains("<svg"), "svg is not allow-listed and must be escaped to literal text")
        XCTAssertTrue(svg.contains("&lt;svg"), "the svg tag is rendered as inert escaped text")
        let math = html("<math href=\"javascript:alert(1)\">x</math>")
        XCTAssertFalse(math.contains("<math"), "math is not allow-listed and must be escaped to literal text")
    }

    func testStripsBackgroundBeaconAttribute() {
        // The obsolete `background` attribute auto-loads a URL on render (a
        // no-click tracking beacon on table/body elements); strip it.
        let out = html("<table background=\"https://evil.example/track.png\"><tr><td>x</td></tr></table>")
        XCTAssertFalse(out.contains("evil.example"), "background beacon must be stripped")
        let kept = html("<p><a href=\"#\" data-background=\"keep\">x</a></p>")
        XCTAssertTrue(kept.contains("data-background=\"keep\""), "data-background is unrelated and must be preserved")
    }

    func testStripsSlashSeparatedEventHandler() {
        // The HTML tokenizer treats a `/` after the tag name (or between
        // attributes) as an attribute boundary, so `<p/onmouseover=…>` and
        // `<img/onerror=…>` are real handlers. The strip must recognize `/` as a
        // separator, not only whitespace.
        let p = html("<p/onmouseover=alert(1)>x</p>")
        XCTAssertFalse(p.lowercased().contains("onmouseover"), "slash-separated handler must be stripped")
        let img = html("<div>\n<img/onerror=alert(1) src=x>\n</div>")
        XCTAssertFalse(img.lowercased().contains("onerror"), "slash-separated handler in a nested tag must be stripped")
    }

    func testStripsSlashSeparatedStyle() {
        let out = html("<p/style=\"position:fixed;top:0\">x</p>")
        XCTAssertFalse(out.lowercased().contains("style"), "slash-separated style must be stripped")
    }

    func testStripsOnclickAndStyleFromDiv() {
        let out = html("<div onclick=\"evil()\" style=\"position:fixed\">hi</div>")
        XCTAssertFalse(out.lowercased().contains("onclick"))
        XCTAssertFalse(out.lowercased().contains("style"))
        XCTAssertTrue(out.contains("hi"), "structure/content preserved")
        XCTAssertTrue(out.contains("<div"), "allow-listed tag preserved")
    }

    func testKeepsOnlyThePageBreaksOfAStyle() {
        let after = " style=\"page-break-after: always;\""
        for style in [
            "page-break-after:always", "page-break-after: always;", "BREAK-AFTER : page !important",
            "position:fixed; page-break-after:always; background:url(https://example.com/x)"
        ] {
            let out = html("<div style=\"\(style)\"></div>")
            XCTAssertTrue(out.contains("<div\(after)></div>"), "\(style): \(out)")
        }
        XCTAssertTrue(html("<div style='page-break-after:always'></div>").contains("<div\(after)></div>"))
        XCTAssertTrue(html("<p style=\"break-before: page; break-after: page\">x</p>").contains(
            "<p style=\"page-break-after: always; page-break-before: always;\">x</p>"
        ))
        for style in [
            "page-break-after:avoid", "color:red", "page-break-inside:always", "x-page-break-after:always",
            "background:url(page-break-after:always)", "/*page-break-after:always*/"
        ] {
            XCTAssertFalse(html("<div style=\"\(style)\">x</div>").contains("style"), style)
        }
    }

    func testSanitizesJavascriptInRawHTMLHref() {
        let out = html("<div><a href=\"javascript:alert(1)\">x</a></div>")
        XCTAssertFalse(out.lowercased().contains("javascript:"))
    }

    func testSanitizesPosterURLInRawHTMLBlock() {
        let out = html("<video src=\"movie.mp4\" poster=\"javascript:alert(1)\"></video>")
        XCTAssertFalse(out.lowercased().contains("javascript:"))
        XCTAssertTrue(out.contains("poster=\"#\""))
        XCTAssertTrue(out.contains("src=\"movie.mp4\""), "safe media URLs should be preserved")
    }

    func testSanitizesEachSrcsetCandidateInRawHTMLBlock() {
        let out =
            html(
                "<picture><source srcset=\"javascript:alert(1) 1x, https://example.com/safe.png 2x\"><img src=\"safe.png\"></picture>"
            )
        XCTAssertFalse(out.lowercased().contains("javascript:"))
        XCTAssertTrue(out.contains("srcset=\"# 1x, https://example.com/safe.png 2x\""))
        XCTAssertTrue(out.contains("src=\"safe.png\""))
    }

    func testPreservesSafeDataImageSrcsetCandidateComma() {
        let png = "data:image/png;base64,iVBORw0KGgo="
        let out = html("<img src=\"safe.png\" srcset=\"\(png) 1x, safe@2x.png 2x\">")

        XCTAssertTrue(out.contains("srcset=\"\(png) 1x, safe@2x.png 2x\""), out)
    }

    // MARK: Raw HTML block element escaping

    //
    // The block parser validates only the opening line's tag, then absorbs the
    // rest of the block verbatim, so a non-allow-listed element can ride inside
    // an allow-listed opener. Each must be escaped to literal text on emit (the
    // export HTML loads into a JS-enabled WebView for PDF/PNG).

    func testEscapesScriptSmuggledIntoAllowListedBlock() {
        let out = html("<div>\n<script>alert(document.cookie)</script>\n</div>")
        XCTAssertFalse(out.contains("<script"), "script tag must not survive as live markup")
        XCTAssertTrue(out.contains("&lt;script&gt;"), "script tag is escaped to literal text")
        XCTAssertTrue(out.contains("<div"), "the allow-listed wrapper is preserved")
    }

    func testEscapesUnterminatedDisallowedTagAtEndOfBlock() {
        let out = html("<div>\n<script")
        XCTAssertFalse(out.lowercased().contains("<script"), "unterminated script tag must not survive as live markup")
        XCTAssertTrue(out.contains("&lt;script"), "unterminated tag is escaped to literal text")
        XCTAssertTrue(out.contains("<div"), "the allow-listed opener is preserved")
    }

    func testEscapesIframeAndFormInsideBlock() {
        let out =
            html("<section>\n<iframe src=\"http://evil\"></iframe>\n<form action=\"/x\"><input></form>\n</section>")
        XCTAssertFalse(out.lowercased().contains("<iframe"))
        XCTAssertFalse(out.lowercased().contains("<form"))
        XCTAssertFalse(out.lowercased().contains("<input"))
        XCTAssertTrue(out.contains("&lt;iframe"))
    }

    func testPreservesSafeInlineTagsInsideBlock() {
        let out = html("<div>\n<strong>bold</strong> and <a href=\"https://example.com\">link</a>\n</div>")
        XCTAssertTrue(out.contains("<strong>"), "safe inline formatting stays live")
        XCTAssertTrue(out.contains("<a href"), "safe anchor stays live")
        XCTAssertTrue(out.contains("https://example.com"))
    }

    func testBlocksSVGDataURL() {
        let svg = "data:image/svg+xml,<svg onload=alert(1)></svg>"
        XCTAssertFalse(html("![x](\(svg))").contains("image/svg+xml"))
    }

    // MARK: Deny-by-default attribute allow-list

    func testUnquotedURLValueWithSlashesPreserved() {
        // An unquoted attribute value ends at whitespace, not `/` (HTML5); the
        // sanitizer used to truncate at the first `/`, mangling URLs and
        // silently blocking unquoted data: images.
        let link = html("<div>\n<a href=https://example.com/a/b?x=1>x</a>\n</div>")
        XCTAssertTrue(link.contains("href=\"https://example.com/a/b?x=1\""), link)
        let img = html("<div>\n<img src=http://e.com/a.png>\n</div>")
        XCTAssertTrue(img.contains("src=\"http://e.com/a.png\""), img)
        let data = html("<div>\n<img src=data:image/png;base64,iVBORw0KGgo=>\n</div>")
        XCTAssertTrue(data.contains("src=\"data:image/png;base64,iVBORw0KGgo=\""), data)
    }

    func testStripsUnknownAttributeFromAllowListedTag() {
        // An attribute that is neither dangerous-by-deny-list nor allow-listed
        // (here a hypothetical `formaction`-style or vendor attribute) is dropped
        // by the allow-list pass even though no deny stripper enumerates it.
        let out = html("<div data-keep=\"y\" contenteditable=\"true\">x</div>")
        XCTAssertTrue(out.contains("data-keep=\"y\""), "data-* attribute survives")
        XCTAssertFalse(out.lowercased().contains("contenteditable"), "unknown attribute dropped by allow-list")
        XCTAssertTrue(out.contains(">x</div>"), "tag and content intact")
    }

    func testKeepsAllowListedStructuralAttributes() {
        let out = html("<table>\n<tr><td colspan=\"2\" headers=\"h1\">cell</td></tr>\n</table>")
        XCTAssertTrue(out.contains("colspan=\"2\""))
        XCTAssertTrue(out.contains("headers=\"h1\""))
    }

    func testAllowListKeepsAriaAndDataPrefixedAttributes() {
        let out = html("<span aria-label=\"note\" data-id=\"7\">x</span>")
        XCTAssertTrue(out.contains("aria-label=\"note\""))
        XCTAssertTrue(out.contains("data-id=\"7\""))
    }

    func testAllowListDoesNotSplitQuotedValueContainingEquals() {
        // A quoted value that itself contains `=` (looking like a nested
        // attribute) must be treated as one attribute, so the allow-listed
        // `title` survives intact and no phantom `onclick` is admitted. Wrapped
        // in a block so the anchor's attributes flow through the block sanitizer.
        let out = html("<div>\n<a href=\"https://e.com\" title=\"a=onclick=b\">x</a>\n</div>")
        XCTAssertTrue(out.contains("title=\"a=onclick=b\""), "quoted value kept whole")
        XCTAssertTrue(out.contains("href=\"https://e.com\""))
    }

    func testAllowListDropsUnknownAttributeButKeepsNeighbours() {
        let out = html("<div>\n<a href=\"https://e.com\" target=\"_blank\" srcdoc=\"y\">x</a>\n</div>")
        XCTAssertFalse(out.lowercased().contains("srcdoc"), "unknown attribute dropped")
        XCTAssertTrue(out.contains("href=\"https://e.com\""))
        XCTAssertTrue(out.contains("target=\"_blank\""))
    }

    func testQuotedGreaterThanDoesNotSplitAnAllowListedTag() {
        // A literal `>` inside a quoted attribute value must not end the tag:
        // the tokenizer previously truncated there, spilling the rest of the
        // tag (and any attributes after it) into visible text.
        let out = html("<div>\n<a href=\"https://e.com\" title=\"a>b\">x</a>\n</div>")
        XCTAssertTrue(
            out.contains("<a href=\"https://e.com\" title=\"a>b\">x</a>"),
            "the tag survives as one unit: \(out)"
        )
    }

    func testHandlerAfterQuotedGreaterThanIsStillStripped() {
        let out = html("<div>\n<p title=\"x>\" onclick=\"evil()\">y</p>\n</div>")
        XCTAssertFalse(out.lowercased().contains("onclick"), "the handler past the quoted > is stripped: \(out)")
    }

    func testUnterminatedDisallowedTagWithOpenQuoteIsEscaped() {
        let out = html("<div>\n<script src=\"x\n</div>")
        XCTAssertFalse(out.contains("<script"), "an unterminated tag with an open quote is escaped: \(out)")
    }
}
