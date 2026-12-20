import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The bundled MathJax build is compiled with `AllPackages`, so chemistry
/// (mhchem), physics, and the common extension packages render without any
/// per-package preference. These lock that coverage in — a future bundle rebuild
/// that dropped a package would regress here rather than silently.
@MainActor
final class MathJaxPackageCoverageTests: XCTestCase {
    private func assertRenders(_ latex: String, file: StaticString = #filePath, line: UInt = #line) {
        let svg = MathJaxSVGRenderer.shared.svg(forLatex: latex)
        XCTAssertTrue(
            svg?.contains("<svg") == true,
            "expected SVG for \(latex), got \(svg ?? "nil")",
            file: file,
            line: line
        )
    }

    func testChemistryMhchem() {
        assertRenders("\\ce{H2O}")
        assertRenders("\\ce{2H2 + O2 -> 2H2O}")
        assertRenders("\\ce{A ->[\\Delta] B}")  // arrow annotations
        assertRenders("\\pu{123 kJ//mol}")       // \pu unit macro
    }

    func testPhysicsPackage() {
        assertRenders("\\bra{\\psi}")
        assertRenders("\\ket{\\phi}")
        assertRenders("\\braket{a|b}")
        assertRenders("\\dv{f}{x}")               // derivative macro
    }

    func testLineBreaksAndTag() {
        assertRenders("\\displaylines{a = b \\\\ c = d}")        // multi-line display
        assertRenders("\\begin{array}{l} a \\\\ b \\end{array}") // \\ within an environment
        assertRenders("x = 1 \\tag{3.1}")                         // manual equation tag
    }

    func testCommonExtensionPackages() {
        assertRenders("\\begin{cases} 1 & x>0 \\\\ 0 & x\\le 0 \\end{cases}") // cases
        assertRenders("a \\coloneqq b")           // mathtools
        assertRenders("\\cancel{x}")              // cancel
        assertRenders("\\bbox[5px]{x}")           // bbox
        assertRenders("\\enclose{circle}{x}")     // enclose
        assertRenders("\\upalpha")                // upgreek
        assertRenders("\\AA")                     // Ångström
    }
}
