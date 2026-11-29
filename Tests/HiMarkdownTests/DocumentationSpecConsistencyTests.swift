import XCTest

final class DocumentationSpecConsistencyTests: XCTestCase {
    func testWorkspaceAppearanceSpecTracksImplementedZoomControls() throws {
        let workspaceAppearanceSpec = try readTextFile("docs/spec/files-workspace-appearance.md")
        let imageSpec = try readTextFile("docs/spec/images-and-raw-html.md")
        let editingSpec = try readTextFile("docs/spec/editing-and-clipboard.md")

        XCTAssertContains(workspaceAppearanceSpec, "### Zoom\n\n**Status:** Supported")
        XCTAssertContains(workspaceAppearanceSpec, "View menu and keyboard shortcuts")
        XCTAssertContains(workspaceAppearanceSpec, "Command-scroll zoom")
        XCTAssertContains(workspaceAppearanceSpec, "pinch-to-zoom on trackpads")
        XCTAssertContains(workspaceAppearanceSpec, "affect display only")
        XCTAssertContains(imageSpec, "### Editor magnification (zoom)\n\n**Status:** Supported")
        XCTAssertContains(editingSpec, "and editor zoom are Supported")
        XCTAssertContains(editingSpec, "| Actual Size | Command+0 |")
        XCTAssertContains(editingSpec, "| Zoom In | Command+= |")
        XCTAssertContains(editingSpec, "| Zoom Out | Command+- |")
    }

    private func readTextFile(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let fileURL = root.appendingPathComponent(relativePath)
        return try String(contentsOf: fileURL, encoding: .utf8)
    }

    private func XCTAssertContains(
        _ text: String,
        _ expected: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            text.contains(expected),
            "Expected text to contain \(expected.debugDescription)",
            file: file,
            line: line
        )
    }
}
