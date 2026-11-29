import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImportedImageReferenceTests: XCTestCase {
    func testMarkupNormalizesSelectedAltText() {
        let markup = MarkdownImportedImageReference.markup(
            relativePath: "assets/diagram one.png",
            fallbackAltStem: "diagram",
            selectedAltText: "  Revenue [chart]\nfinal  "
        )

        XCTAssertEqual(markup, #"![Revenue \[chart\] final](assets/diagram%20one.png)"#)
    }
}
