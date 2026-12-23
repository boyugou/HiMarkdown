import XCTest
@testable import HiMarkdown

/// Tests that run whole document windows beside each other, without ever
/// putting one on the screen, against files and stores in a temporary folder.
@MainActor
class HiddenWindowsTestCase: XCTestCase {
    private(set) nonisolated(unsafe) var app: HiddenWindowsApp!

    override func setUpWithError() throws {
        let app = try MainActor.assumeIsolated { try HiddenWindowsApp() }
        self.app = app
    }

    override func tearDown() {
        let app = app
        self.app = nil
        MainActor.assumeIsolated { app?.end() }
    }

    /// Two saved files, and one window that shows them with the second in front.
    func twoTabs(
        _ first: String = "First", _ second: String = "Second"
    ) async throws -> (window: DocumentWindow, a: URL, b: URL, idOfB: UUID) {
        let a = try app.file("a.md", first), b = try app.file("b.md", second)
        let window = try await app.open(.files([a, b]), showing: ["a.md", "b.md"])
        try await app.wait("the second file is in the editor") { try self.app.editor(in: window).string == second }
        return (window, a, b, try XCTUnwrap(window.active?.sessionID))
    }
}
