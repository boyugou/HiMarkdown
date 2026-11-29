import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Tests the layout decision (`.rendered` vs `.fallback`) of
/// `BlockMathRenderer`, not the produced pixels. Constructs the native path
/// draws (fractions, scripts, symbols, supported grid environments) render
/// natively; everything else the native path declines is rendered by the
/// MathJax fallback on the main thread, so only an empty or whitespace body
/// yields `.fallback` there.
@MainActor
final class BlockMathRendererTests: XCTestCase {
    private func isRendered(_ latex: String) -> Bool {
        if case .rendered(let image) = BlockMathRenderer.layout(latex: latex, pointSize: 16, color: .labelColor) {
            XCTAssertGreaterThan(image.size.width, 0, "rendered image should have non-zero width")
            XCTAssertGreaterThan(image.size.height, 0, "rendered image should have non-zero height")
            return true
        }
        return false
    }

    func testFractionRenders() {
        XCTAssertTrue(isRendered(#"\frac{1}{2}"#))
    }

    func testScriptsRender() {
        XCTAssertTrue(isRendered("x^2 + y^2 = z^2"))
    }

    func testSymbolsRender() {
        XCTAssertTrue(isRendered(#"\alpha + \beta"#))
    }

    func testSqrtRendersViaMathJax() {
        // The native path declines `\sqrt`; MathJax renders it.
        XCTAssertTrue(isRendered(#"\sqrt{2}"#))
    }

    func testMultilineEquationKeepsItsSizeWithWindowsLineEndings() {
        func size(_ lineBreak: String) -> CGSize? {
            let body = "x^2 +" + lineBreak + "y^2 = z^2"
            guard case .rendered(let image) = BlockMathRenderer.layout(latex: body, pointSize: 16, color: .black)
            else { return nil }
            return image.size
        }
        let sizeWithLF = size("\n")
        XCTAssertNotNil(sizeWithLF)
        XCTAssertEqual(size("\r\n"), sizeWithLF)
    }

    func testMatrixRenders() {
        XCTAssertTrue(isRendered(#"\begin{matrix} a & b \\ c & d \end{matrix}"#))
    }

    func testPmatrixRenders() {
        XCTAssertTrue(isRendered(#"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#))
    }

    func testBmatrixRenders() {
        XCTAssertTrue(isRendered(#"\begin{bmatrix} a & b \\ c & d \end{bmatrix}"#))
    }

    func testVmatrixRenders() {
        XCTAssertTrue(isRendered(#"\begin{vmatrix} a & b \\ c & d \end{vmatrix}"#))
    }

    func testCasesRenders() {
        XCTAssertTrue(isRendered(#"\begin{cases} x & y \\ a & b \end{cases}"#))
    }

    func testNestedScriptExponentRoutesToMathJax() {
        // `e^{-x^2}` has a script nested inside a braced script; the native
        // scalar pass cannot stack it, so it declines and MathJax renders it.
        XCTAssertFalse(BlockMathRenderer.canRenderScalar("e^{-x^2}"))
        XCTAssertTrue(isRendered("e^{-x^2}"))
    }

    func testSimpleScriptStaysNativeScalar() {
        XCTAssertTrue(BlockMathRenderer.canRenderScalar("e^{x}"))
        XCTAssertTrue(BlockMathRenderer.canRenderScalar("x^{2}"))
        XCTAssertTrue(BlockMathRenderer.canRenderScalar(#"x_{\alpha}"#))
    }

    func testAlignmentEnvironmentsRenderViaMathJax() {
        // Alignment points, `array`, and `gather` are declined by the native
        // path and rendered by MathJax.
        XCTAssertTrue(isRendered(#"\begin{align} a &= b \end{align}"#))
        XCTAssertTrue(isRendered(#"\begin{array}{cc} a & b \end{array}"#))
        XCTAssertTrue(isRendered(#"\begin{gather} a \\ b \end{gather}"#))
    }

    func testMatrixWithEmptyRowsDoesNotCrash() {
        // Mismatched/empty rows must not trap; either outcome is acceptable.
        _ = isRendered(#"\begin{matrix} \\ \\ \end{matrix}"#)
        _ = isRendered(#"\begin{pmatrix} a \\ b & c \\ \end{pmatrix}"#)
    }

    func testTopLevelRowBreakRendersViaMathJax() {
        XCTAssertTrue(isRendered(#"a + b \\ c + d"#))
    }

    func testUnknownCommandRendersViaMathJax() {
        // MathJax renders an undefined macro as its own flagged error glyph
        // rather than throwing, so it still produces an image.
        XCTAssertTrue(isRendered(#"\unknownmacro{x}"#))
    }

    func testEmptyBodyFallsBack() {
        // Neither path produces an image for an empty or whitespace body.
        XCTAssertFalse(isRendered(""))
        XCTAssertFalse(isRendered("   "))
    }
}

final class BlockMathRendererThreadingTests: XCTestCase {
    func testMathJaxFallbackDoesNotTrapWhenCalledOffMainThread() {
        let rendered = expectation(description: "background renderer returned")
        DispatchQueue.global(qos: .userInitiated).async {
            _ = BlockMathRenderer.layout(latex: #"\sqrt{2}"#, pointSize: 16, color: .black)
            rendered.fulfill()
        }
        wait(for: [rendered], timeout: 2)
    }
}
