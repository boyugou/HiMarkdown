import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RecentItemRowPresentationTests: XCTestCase {
    func testBuildsReadableLabelsForRecentFile() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Writing/Release Notes.md")

        let presentation = RecentItemRowPresentation(url: url)

        XCTAssertEqual(presentation.fileName, "Release Notes.md")
        XCTAssertEqual(presentation.parentFolderName, "Writing")
        XCTAssertEqual(presentation.accessibilityLabel, "Open recent document Release Notes.md from Writing")
        XCTAssertEqual(presentation.helpText, "Open /Users/alex/Documents/Writing/Release Notes.md")
    }

    func testFallsBackForRootLevelRecentFile() {
        let url = URL(fileURLWithPath: "/Draft.md")

        let presentation = RecentItemRowPresentation(url: url)

        XCTAssertEqual(presentation.fileName, "Draft.md")
        XCTAssertEqual(presentation.parentFolderName, "/")
        XCTAssertEqual(presentation.accessibilityLabel, "Open recent document Draft.md from /")
    }

    func testNamesAFolderAsAFolder() {
        let url = URL(fileURLWithPath: "/Volumes/Notes/Field notes", isDirectory: true)

        let presentation = RecentItemRowPresentation(url: url, isFolder: true)

        XCTAssertEqual(presentation.fileName, "Field notes")
        XCTAssertEqual(presentation.parentFolderName, "Notes")
        XCTAssertEqual(presentation.accessibilityLabel, "Open recent folder Field notes in Notes")
    }
}
