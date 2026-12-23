import XCTest
@testable import HiMarkdowniOS

/// Verifies the browser's hardware-keyboard shortcuts are registered with the
/// expected key + modifier combinations (the actions are exercised by the
/// store/import tests; this guards the bindings).
@MainActor
final class MyFilesKeyCommandTests: XCTestCase {
    func testBrowserExposesExpectedShortcuts() {
        let browser = MyFilesViewController(directory: FileManager.default.temporaryDirectory, isRoot: false)
        let commands = browser.keyCommands ?? []

        func has(_ input: String, _ flags: UIKeyModifierFlags) -> Bool {
            commands.contains { $0.input == input && $0.modifierFlags == flags }
        }
        XCTAssertTrue(has("n", .command), "new document is Command-N")
        XCTAssertTrue(has("n", [.command, .shift]), "new folder is Command-Shift-N")
        XCTAssertTrue(has("o", .command), "open from Files is Command-O")
        XCTAssertTrue(has("f", .command), "find is Command-F")
        XCTAssertTrue(
            commands.allSatisfy { ($0.title ?? "").isEmpty == false },
            "each shortcut has a title for the Command-hold HUD"
        )
    }
}
