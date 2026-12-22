import XCTest
@testable import MarkdownRender

@MainActor
final class MathJaxCommandDefinitionTests: XCTestCase {
    func testFormulasInALongDocumentCanUseCommandsDefinedInIt() throws {
        let uses = (1...200).map { "Here $\\hmTestSet_{\($0)}$ is used." }
        let source = "$$\n\\newcommand{\\hmTestSet}{\\mathbb{Q}} \\hmTestSet\n$$\n\n" + uses.joined(separator: "\n\n")
        _ = MarkdownAttributeRenderer().render(source, width: 600, activeRanges: [])
        let direct = try XCTUnwrap(MathJaxSVGRenderer.shared.drawing(for: .init(
            latex: "\\mathbb{Q}_{150}",
            display: false
        )))
        for number in [1, 2, 3, 4, 150, 200] {
            let used = try XCTUnwrap(MathJaxSVGRenderer.shared.drawing(for: .init(
                latex: "\\hmTestSet_{\(number)}",
                display: false
            )))
            XCTAssertTrue(used.elements.allSatisfy { $0.style.fill == .text }, "an unknown command is red")
            if number == 150 { XCTAssertEqual(used.bounds, direct.bounds) }
        }
    }
}
