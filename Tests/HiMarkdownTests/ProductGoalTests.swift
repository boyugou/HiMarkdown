import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ProductGoalTests: XCTestCase {
    func testReadmeDocumentsTheActiveIPadAndIPhoneApp() throws {
        let readme = try readText("README.md")

        // The iOS/iPadOS app ships from `Apps/iOS` over the shared SwiftPM
        // packages, so the README presents it as a full second surface, not a
        // deferred one, and frames it as a touch-native form of the shared
        // engine rather than a narrow port.
        for phrase in [
            "iPadOS and iOS, a full second surface",
            "Apps/iOS",
            "shared renderer",
            "shared edit calculators",
            "dedicated touch app"
        ] {
            XCTAssertTrue(readme.localizedCaseInsensitiveContains(phrase), "Missing \(phrase)")
        }

        // iOS is no longer a non-goal; only the genuine first-version
        // exclusions remain in that section.
        let nonGoals = String(readme[(readme.range(of: "## Non-goals")?.lowerBound ?? readme.endIndex)...])
        XCTAssertFalse(nonGoals.contains("Apps/iOS"), "iOS app must not be listed as a non-goal")
    }

    func testWelcomeSampleReadsLikeAProductSurfaceRatherThanAPrototypeNote() {
        let sample = MarkdownDocument.sample.text

        for phrase in [
            "initial build",
            "intentionally narrow",
            "prove the editor architecture",
            "before expanding",
            "prototype"
        ] {
            XCTAssertFalse(
                sample.localizedCaseInsensitiveContains(phrase),
                "Sample document should not expose prototype copy: \(phrase)"
            )
        }

        XCTAssertTrue(sample.contains("true WYSIWYG"))
        XCTAssertTrue(sample.contains("plain `.md` files"))
        XCTAssertTrue(sample.contains("long-document"))
    }

    func testEditingSpecStaysMacOSNativeInsteadOfCrossPlatformShortcutDrift() throws {
        let editingSpec = try readText("docs/spec/editing-and-clipboard.md")

        XCTAssertTrue(editingSpec.contains("Hi Markdown is a macOS-native editor."))
        XCTAssertTrue(editingSpec.contains("App Shortcuts"))
        XCTAssertTrue(editingSpec.contains("Command+"))
        XCTAssertFalse(editingSpec.contains("Windows/Linux"))
        XCTAssertFalse(editingSpec.contains("Ctrl+"))
        XCTAssertFalse(editingSpec.contains("conf.user.json"))
    }

    private func readText(_ relativePath: String) throws -> String {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = packageRoot.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
