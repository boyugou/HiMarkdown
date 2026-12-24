import XCTest
@testable import HiMarkdowniOS

@MainActor
final class SlowNoteTests: NotesTestCase {
    func testRepeatedly() async throws {
        for round in 0..<60 {
            Trace.log("round \(round)")
            let index = try await open("Index.md", "[[plans/2027/Fresh page]]")
            XCTAssertTrue(index.controller.openLink(atCharacterIndex: 4))
            try await waitFor { openName == "Fresh page.md" }
            Trace.log("fresh")
            workspace.split.openDocument(root.appendingPathComponent("Index.md"))
            try await waitFor { files == ["Index.md"] }
        }
    }
}
