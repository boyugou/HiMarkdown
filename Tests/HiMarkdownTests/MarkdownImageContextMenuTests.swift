import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageContextMenuTests: XCTestCase {
    @MainActor
    func testImageContextMenuExplainsRemoteImageAddressAction() throws {
        let container = MarkdownTextViewContainer()
        let source = "![diagram](https://example.com/diagram.png)"
        container.updateText(source)
        let menu = NSMenu()

        container.textView.appendImageContextMenuItems(
            to: menu,
            atCharacterIndex: (source as NSString).range(of: "diagram").location
        )

        let copyItem = try XCTUnwrap(menu.item(withTitle: "Copy Image Address"))
        XCTAssertEqual(copyItem.representedObject as? String, "https://example.com/diagram.png")
        XCTAssertEqual(copyItem.toolTip, "Copy Image Address")
    }

    @MainActor
    func testImageContextMenuExplainsLocalImagePathAndRevealActions() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let imageDirectory = directory.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
        let imageURL = imageDirectory.appendingPathComponent("diagram.png")
        FileManager.default.createFile(atPath: imageURL.path, contents: Data([0x89, 0x50, 0x4E, 0x47]))
        defer { try? FileManager.default.removeItem(at: directory) }

        let container = MarkdownTextViewContainer()
        container.documentURL = directory.appendingPathComponent("note.md")
        let source = "![diagram](images/diagram.png)"
        container.updateText(source)
        let menu = NSMenu()

        container.textView.appendImageContextMenuItems(
            to: menu,
            atCharacterIndex: (source as NSString).range(of: "diagram").location
        )

        let copyItem = try XCTUnwrap(menu.item(withTitle: "Copy Image Path"))
        XCTAssertEqual(copyItem.representedObject as? String, imageURL.path)
        XCTAssertEqual(copyItem.toolTip, "Copy Image Path")

        let revealItem = try XCTUnwrap(menu.item(withTitle: "Reveal Image in Finder"))
        XCTAssertEqual(revealItem.representedObject as? URL, imageURL)
        XCTAssertEqual(revealItem.toolTip, "Reveal Image in Finder")
    }
}
