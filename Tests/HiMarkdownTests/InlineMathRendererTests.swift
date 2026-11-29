import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class InlineMathRendererTests: XCTestCase {
    private func render(_ latex: String) -> NSAttributedString {
        InlineMathRenderer.attributedString(forLatex: latex, pointSize: 16, color: .labelColor)
    }

    func testGreekAlpha() {
        XCTAssertTrue(render("\\alpha").string.contains("\u{03B1}"))
    }

    func testGreekPhiAndEpsilonVariantsMatchLaTeXConvention() {
        // Per the unicode-math mapping: \phi is the straight U+03D5, \varphi the
        // looped U+03C6, \epsilon the lunate U+03F5 (distinct from \varepsilon
        // U+03B5). These were previously swapped / collapsed.
        XCTAssertTrue(render("\\phi").string.contains("\u{03D5}"))
        XCTAssertTrue(render("\\varphi").string.contains("\u{03C6}"))
        XCTAssertTrue(render("\\epsilon").string.contains("\u{03F5}"))
        XCTAssertTrue(render("\\varepsilon").string.contains("\u{03B5}"))
    }

    func testMacroInsideBracedSuperscriptResolvesToGlyph() {
        // `e^{i\pi}` — the `\pi` nested in the braced superscript must render as
        // π, not the literal backslash spelling the per-character pass produced.
        let rendered = render(#"e^{i\pi}"#).string
        XCTAssertTrue(rendered.contains("\u{03C0}"), "the superscript \\pi renders as π")
        XCTAssertFalse(rendered.contains("\\pi"), "no literal backslash-pi leaks: \(rendered)")
    }

    func testMacroInsideBracedSubscriptResolvesToGlyph() {
        let rendered = render(#"x_{\alpha}"#).string
        XCTAssertTrue(rendered.contains("\u{03B1}"), "the subscript \\alpha renders as α")
        XCTAssertFalse(rendered.contains("\\alpha"), "no literal backslash-alpha leaks: \(rendered)")
    }

    func testNumericBracedSuperscriptKeepsTheUnicodeForm() {
        // The common simple case stays crisp: `x^{2}` keeps the Unicode ².
        XCTAssertTrue(render("x^{2}").string.contains("\u{00B2}"), "x^{2} keeps the Unicode superscript ²")
        // …and an all-numeric run stays Unicode too.
        XCTAssertTrue(render("x^{23}").string.contains("\u{00B2}\u{00B3}"), "x^{23} keeps ²³")
    }

    func testMixedBracedScriptRendersAtUniformSize() {
        // `x^{2k}`: `2` has a Unicode superscript form, `k` does not. Rendering `2`
        // full-size (²) and `k` shrunk+raised misaligns them, so the whole run uses
        // the offset script font instead — the literal `2k`, no Unicode ².
        let rendered = render("x^{2k}").string
        XCTAssertTrue(rendered.contains("2k"), "mixed script renders the literal 2k uniformly: \(rendered)")
        XCTAssertFalse(rendered.contains("\u{00B2}"), "no Unicode ² when the script run is mixed: \(rendered)")
    }

    func testNestedScriptInsideAGroupRoutesToRichLayout() {
        // A script group with its own nested script can't be stacked by the
        // single-line pass, so it must go to MathJax rather than leak `^`/`_`.
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout("e^{-x^2}"), "Gaussian exponent has a nested script")
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout("x^{a^{b}}"))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout("x_{i_{j}}"))
    }

    func testSimpleAndMacroScriptGroupsStayNative() {
        // No nested script => the fast native path still handles these.
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout("x^{2}"))
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"x_{\alpha}^{\beta}"#))
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"e^{i\pi}"#))
    }

    func testRequiresRichLayoutForStackedAndRadicalConstructs() {
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\frac{a}{b}"#))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\sqrt{x}"#))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\binom{n}{k}"#))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\begin{matrix} a & b \end{matrix}"#))
    }

    func testDoesNotRequireRichLayoutForSymbolsAndScripts() {
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"\alpha + \beta"#))
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout("x^2 + y_1"))
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"\sum_{i=1}^{n} i"#))
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"\int_0^\infty e^{-x}\,dx"#))
    }

    func testRequiresRichLayoutForUnknownLetterCommands() {
        // Commands the Unicode pass cannot render (accents, text, delimiters)
        // must route to MathJax instead of leaking "\hat" etc. as literal text.
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\hat{x}"#))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\vec{v}"#))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\text{if } x > 0"#))
        XCTAssertTrue(InlineMathRenderer.requiresRichLayout(#"\left( x \right)"#))
    }

    func testSpacingMacroDoesNotForceRichLayout() {
        // `\,` is a non-letter escape the Unicode pass handles; it must not be
        // mistaken for an unknown command that needs MathJax.
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"a\,b"#))
        XCTAssertFalse(InlineMathRenderer.requiresRichLayout(#"\{x\}"#))
    }

    func testSumWithSubAndSuperscript() {
        let string = render("\\sum_{i=1}^{n}").string
        XCTAssertTrue(string.contains("\u{2211}"))
        // n has a Unicode superscript form.
        XCTAssertTrue(string.contains("\u{207F}"))
        // Subscript content i=1 is preserved (i and 1 in subscript forms).
        XCTAssertTrue(string.contains("\u{2081}"))
    }

    func testSimpleSuperscript() {
        let string = render("x^2").string
        XCTAssertTrue(string.contains("x"))
        XCTAssertTrue(string.contains("\u{00B2}"))
    }

    func testSubscript() {
        let string = render("H_2O").string
        XCTAssertTrue(string.contains("\u{2082}"))
        XCTAssertTrue(string.contains("H"))
        XCTAssertTrue(string.contains("O"))
    }

    func testFraction() {
        XCTAssertTrue(render("\\frac{1}{2}").string.contains("1\u{2044}2"))
    }

    func testRelations() {
        XCTAssertTrue(render("\\leq").string.contains("\u{2264}"))
        XCTAssertTrue(render("\\to").string.contains("\u{2192}"))
    }

    func testUnknownCommandPassesThrough() {
        XCTAssertEqual(render("\\notareal").string, "\\notareal")
    }

    func testEmptyString() {
        XCTAssertEqual(render("").string, "")
    }

    func testMixedGreekAndOperator() {
        XCTAssertEqual(render("\\alpha + \\beta").string, "\u{03B1} + \u{03B2}")
    }

    func testThinSpaceMacroRendersAsSpaceNotComma() {
        // `\,` is a thin space, not a literal comma. Regression: it used to leak
        // through as "," because the backslash-then-non-letter branch emitted the
        // symbol verbatim.
        let string = render("a\\,b").string
        XCTAssertFalse(string.contains(","), "thin-space macro must not render as a comma")
        XCTAssertEqual(string, "a\u{2009}b")
    }

    func testOtherSpacingMacrosRenderAsSpaces() {
        XCTAssertEqual(render("a\\;b").string, "a\u{2004}b")
        XCTAssertEqual(render("a\\:b").string, "a\u{2005}b")
        XCTAssertEqual(render("a\\ b").string, "a b")
    }

    func testNegativeThinSpaceEmitsNothing() {
        XCTAssertEqual(render("a\\!b").string, "ab")
    }

    func testScriptOperandCommandResolvesToGlyph() {
        // `^\infty` must render the infinity glyph as a superscript, not the
        // literal text "\infty" (regression: only the backslash was consumed as
        // the operand, leaking the command name as body text).
        let string = render("^\\infty").string
        XCTAssertTrue(string.contains("\u{221E}"), "should contain the infinity glyph")
        XCTAssertFalse(string.contains("infty"), "command name must not leak as literal text")
    }

    func testIntegralWithLimitsRendersSymbolsNotLiteralCommands() {
        let string = render("\\int_0^\\infty e^{-x}\\,dx").string
        XCTAssertTrue(string.contains("\u{222B}"), "integral sign")
        XCTAssertTrue(string.contains("\u{221E}"), "infinity as the upper limit")
        XCTAssertFalse(string.contains("infty"), "no leaked command name")
        XCTAssertFalse(string.contains(","), "thin space, not a comma")
    }

    func testExtendedSymbolsRender() {
        XCTAssertTrue(render("\\cong").string.contains("\u{2245}"))
        XCTAssertTrue(render("\\langle x \\rangle").string.contains("\u{27E8}"))
        XCTAssertTrue(render("\\langle x \\rangle").string.contains("\u{27E9}"))
        XCTAssertTrue(render("\\therefore").string.contains("\u{2234}"))
        XCTAssertTrue(render("\\bigcup").string.contains("\u{22C3}"))
        XCTAssertTrue(render("\\hbar").string.contains("\u{210F}"))
    }
}
