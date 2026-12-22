import AppKit
import XCTest
@testable import MarkdownRender

@MainActor
final class MathJaxSVGDrawingTests: XCTestCase {
    private func drawing(_ latex: String, display: Bool = true) throws -> MathJaxSVGDrawing {
        let svg = try XCTUnwrap(MathJaxSVGRenderer.shared.svg(forLatex: latex, display: display), latex)
        return try XCTUnwrap(MathJaxSVGDrawing(svg: svg), latex)
    }

    /// Draws the way the editor does: into a flipped context, at 2x.
    private func bitmap(_ latex: String, pointSize: CGFloat = 40, color: NSColor = .black) throws -> NSBitmapImageRep {
        let image = try XCTUnwrap(
            MathFormula(latex: latex, display: true, pointSize: pointSize, color: color)
        ).image
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * 2, pixelsHigh: Int(image.size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap)).cgContext
        context.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
        context.scaleBy(x: 2, y: -2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        image.draw(
            in: NSRect(origin: .zero, size: image.size), from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
        return bitmap
    }

    private func inkCount(_ bitmap: NSBitmapImageRep, rows: Range<Int>, where matches: (NSColor) -> Bool = { _ in
        true
    }) -> Int {
        rows.reduce(0) { total, y in
            total + (0..<bitmap.pixelsWide).count { x in
                guard let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.5 else { return false }
                return matches(color)
            }
        }
    }

    func testEveryShapeMathJaxWritesIsDrawn() throws {
        let formulas = [
            "E = mc^2", "\\int_0^1 x^2\\,dx = \\frac{1}{3}", "\\sqrt[3]{x+y}",
            "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}",
            "\\begin{array}{|c:c|} \\hline a & b \\\\ \\hdashline c & d \\\\ \\hline \\end{array}", "x^2 \\tag{3}",
            "\\color{red}{x}", "\\colorbox{yellow}{x}", "\\boxed{x}", "\\cancel{x}\\bcancel{y}\\xcancel{z}",
            "\\cancelto{0}{x}",
            "\\enclose{circle,roundedbox,longdiv,updiagonalarrow,phasorangle,actuarial,madruwb}{x}",
            "\\bbox[5px,border:2px solid blue]{x}", "\\bbox[border:2px dashed blue]{x}", "\\fcolorbox{red}{ivory}{x}",
            "\\overbrace{a+b+c+d+e}^{n}", "\\left(\\begin{matrix}1\\\\2\\\\3\\\\4\\\\5\\end{matrix}\\right)",
            "\\text{if 否则}",
            "\\href{https://example.org}{y}", "\\ce{2H2 + O2 -> 2H2O}",
            "\\begin{CD} A @>a>> B \\\\ @VVV @AAA \\\\ C @= D \\end{CD}",
            "\\undefinedcommand x", "\\frac{1}", "\\rule{2em}{1em}", "\\unicode{x1F600}", "\\style{color:blue}{x}"
        ]
        for formula in formulas {
            let drawing = try drawing(formula)
            XCTAssertEqual(drawing.unsupported, [], formula)
            XCTAssertFalse(drawing.elements.isEmpty, formula)
        }
    }

    func testAFormulaIsDrawnUpright() throws {
        // The line of \overline is the widest run of ink, at the top.
        let bitmap = try bitmap("\\overline{x}")
        let half = bitmap.pixelsHigh / 2
        let widest = (0..<bitmap.pixelsHigh).max { inkCount(bitmap, rows: $0..<$0 + 1) < inkCount(
            bitmap,
            rows: $1..<$1 + 1
        ) }
        XCTAssertLessThan(try XCTUnwrap(widest), half)
    }

    func testColorsInsideAFormulaAreKept() throws {
        let bitmap = try bitmap("y + \\color{red}{x}", color: .blue)
        let all = 0..<bitmap.pixelsHigh
        XCTAssertGreaterThan(inkCount(bitmap, rows: all) { $0.redComponent > 0.8 && $0.blueComponent < 0.3 }, 50)
        XCTAssertGreaterThan(inkCount(bitmap, rows: all) { $0.blueComponent > 0.8 && $0.redComponent < 0.3 }, 50)
    }

    func testTableLinesAreDrawn() throws {
        let plain = try bitmap("\\begin{array}{cc} a & b \\end{array}")
        let ruled = try bitmap("\\begin{array}{cc} \\hline a & b \\\\ \\hline \\end{array}")
        func widestRow(_ bitmap: NSBitmapImageRep) -> Double {
            Double((0..<bitmap.pixelsHigh).map { inkCount(bitmap, rows: $0..<$0 + 1) }.max() ?? 0) /
                Double(bitmap.pixelsWide)
        }
        XCTAssertLessThan(widestRow(plain), 0.7)
        XCTAssertGreaterThan(widestRow(ruled), 0.9)
    }

    func testShapesOutsideTheBoxAreNotCutOff() throws {
        // \smash gives its content no height, so all of it is outside the box.
        let drawing = try drawing("\\smash{M}")
        for element in drawing.elements { XCTAssertTrue(drawing.bounds.contains(element.inkBounds)) }
        XCTAssertGreaterThan(drawing.bounds.height, 600)
    }

    func testTheBaselineIsUnderTheLetters() throws {
        func depth(_ latex: String) throws -> CGFloat {
            try XCTUnwrap(MathFormula(latex: latex, display: false, pointSize: 17, color: .black)).baselineDepth
        }
        XCTAssertEqual(try depth("x"), 0, accuracy: 0.5)
        XCTAssertGreaterThan(try depth("y"), 2)
        XCTAssertGreaterThan(try depth("\\frac{a}{b}"), try depth("y"))
    }

    func testAFormulaWithItsOwnNumberShowsBoth() throws {
        let plain = try drawing("x^2")
        let tagged = try drawing("x^2 \\tag{3}")
        XCTAssertEqual(tagged.elements.count, plain.elements.count + 3)
        let left = tagged.elements.map(\.inkBounds.minX).min() ?? 0
        let right = tagged.elements.map(\.inkBounds.maxX).max() ?? 0
        XCTAssertGreaterThanOrEqual(left, tagged.bounds.minX)
        XCTAssertLessThanOrEqual(right, tagged.bounds.maxX)
        XCTAssertGreaterThan((right - left) / tagged.bounds.width, 0.4)
    }

    func testArcsAndRotationsFollowSVG() throws {
        let arc = try XCTUnwrap(MathJaxSVGSyntax.path("M 33.5 -188.5 a 183.3 443.5 0 0,1 0 1088 L 2100 899.5"))
        // The radius grows to reach the end, and the bulge is to the right.
        XCTAssertEqual(arc.currentPoint, CGPoint(x: 2100, y: 899.5))
        let bulge = try XCTUnwrap(MathJaxSVGSyntax.path("M 0 0 a 10 20 0 0,1 0 40")).boundingBoxOfPath
        XCTAssertEqual(bulge.maxX, 10, accuracy: 0.1)
        XCTAssertEqual(bulge.minX, 0, accuracy: 0.1)
        let turned = CGPoint(x: 2, y: 1).applying(MathJaxSVGSyntax.transform("rotate(90 1 1)"))
        XCTAssertEqual(turned.x, 1, accuracy: 0.001)
        XCTAssertEqual(turned.y, 2, accuracy: 0.001)
        XCTAssertNil(MathJaxSVGSyntax.path("M 0 0 s 1 1 2 2"))
    }

    func testAnEmptyBodyHasNoImage() {
        for body in ["", "  ", "\n"] {
            XCTAssertNil(MathFormula(latex: body, display: true, pointSize: 17, color: .black))
        }
    }

    func testWindowsLineEndingsDoNotChangeTheSize() throws {
        func size(_ latex: String) throws -> CGSize {
            try XCTUnwrap(MathFormula(latex: latex, display: true, pointSize: 20, color: .black)).size
        }
        XCTAssertEqual(try size("a = b\n+ \\frac{1}{2}\n"), try size("a = b\r\n+ \\frac{1}{2}\r\n"))
    }

    func testFormulasPreparedTogetherMatchOnesLaidOutAlone() throws {
        let formulas = (0..<200).map { MathJaxSVGRenderer.Formula(latex: "\\frac{q_{\($0)}}{2}", display: true) }
        MathJaxSVGRenderer.shared.prepare(formulas)
        for formula in formulas {
            let alone = try XCTUnwrap(
                MathJaxSVGRenderer.shared.svg(forLatex: formula.latex)
                    .flatMap { MathJaxSVGDrawing(svg: $0) }
            )
            let prepared = try XCTUnwrap(MathJaxSVGRenderer.shared.drawing(for: formula))
            XCTAssertEqual(prepared.bounds, alone.bounds)
            XCTAssertEqual(prepared.elements.map(\.inkBounds), alone.elements.map(\.inkBounds))
        }
    }
}
