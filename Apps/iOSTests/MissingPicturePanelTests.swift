import XCTest
@testable import HiMarkdowniOS
@testable import MarkdownRender

@MainActor
final class MissingPicturePanelTests: XCTestCase {
    func testThePageSaysWhyAPictureIsMissingUntilItArrives() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = "Above.\n\n![The lake](lake.png)\n\nBelow."
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        controller.documentURL = folder.appendingPathComponent("Note.md")
        controller.source = source
        controller.applyRendering(preservingSelection: true)
        func preview() throws -> MarkdownImagePreview {
            let place = (source as NSString).range(of: "The lake").location
            let value = controller.textView.textStorage.attribute(
                .hiMarkdownImagePreview, at: place, effectiveRange: nil
            )
            return try XCTUnwrap(value as? MarkdownImagePreview)
        }

        let panel = try preview()
        XCTAssertNil(panel.image)
        XCTAssertEqual(panel.missingPicture?.title, "The lake")
        XCTAssertEqual(panel.missingPicture?.detail, "Not found: lake.png")
        XCTAssertEqual(panel.layerImage.size, panel.bounds.size)
        XCTAssertEqual(
            controller.accessibilitySpokenValue()?.string, "Above.\n\nThe lake, Not found: lake.png\n\nBelow."
        )

        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
        try XCTUnwrap(picture.pngData()).write(to: folder.appendingPathComponent("lake.png"))
        controller.renderAgain()
        XCTAssertNotNil(try preview().image)
        XCTAssertNil(try preview().missingPicture)
        XCTAssertEqual(controller.source, source)
    }
}
