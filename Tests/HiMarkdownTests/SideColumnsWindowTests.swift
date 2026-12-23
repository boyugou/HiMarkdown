import AppKit
import XCTest
@testable import HiMarkdown

/// The side columns in the real content of a window that is never shown.
@MainActor
final class SideColumnsWindowTests: XCTestCase {
    private var app: HiddenWindowsApp!

    override func setUp() async throws {
        overridePreference(EditorPreferences.outlineVisibleKey, with: true)
        app = try HiddenWindowsApp()
    }

    override func tearDown() async throws {
        app.end()
        app = nil
    }

    func testColumnsLeaveAndReturnWithTheWidthOfTheWindow() async throws {
        let files = [try app.file("a.md", "# One"), try app.file("b.md", "# Two")]
        let document = try await app.open(.files(files, folder: nil), showing: ["a.md", "b.md"])
        let window = try XCTUnwrap(document.window)
        let editor = try XCTUnwrap(document.positions.editor)

        func drag(to width: CGFloat, leaves page: ClosedRange<CGFloat>) async throws {
            var current = window.frame.width
            while current != width {
                current = current < width ? min(current + 25, width) : max(current - 25, width)
                window.setContentSize(NSSize(width: current, height: 600))
                try await Task.sleep(for: .milliseconds(16))
            }
            try await app.wait("a page of \(page), not of \(editor.bounds.width), in \(width)") {
                page.contains(editor.bounds.width) && window.contentView?.frame.width == width
            }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertTrue(page.contains(editor.bounds.width), "\(editor.bounds.width) in \(width)")
        }

        // The second document brings the sidebar; the outline was asked for.
        // The sidebar may give a little of its width before a column closes.
        try await drag(to: 1100, leaves: 580...620)
        try await drag(to: 800, leaves: 560...600)
        try await drag(to: 500, leaves: 500...500)
        try await drag(to: 800, leaves: 560...600)
        try await drag(to: 1100, leaves: 580...620)
        try await drag(to: 500, leaves: 500...500)
        XCTAssertFalse(window.isVisible)
    }
}
