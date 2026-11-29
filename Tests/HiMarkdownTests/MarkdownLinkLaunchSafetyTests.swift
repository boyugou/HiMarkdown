import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A Markdown file can name any path on the machine as a link target, and one
/// Command-click hands that target to the system opener, which would start an
/// application, run a script in Terminal, or launch an installer. Targets that
/// run code are revealed in Finder instead; documents still open normally.
final class MarkdownLinkLaunchSafetyTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LinkLaunchSafety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testApplicationBundlesScriptsAndInstallersLaunchCode() {
        for name in ["Calculator.app", "run.command", "setup.sh", "tool.py", "Install.pkg", "Install.mpkg",
                     "flow.workflow", "x.scpt", "x.applescript", "lib.jar", "disk.dmg"] {
            XCTAssertTrue(
                MarkdownLinkActivationResolver.launchesCode(URL(fileURLWithPath: "/tmp/\(name)")),
                "\(name) must not be opened by a link click"
            )
        }
    }

    func testDocumentsAndImagesDoNotLaunchCode() {
        for name in ["notes.md", "readme.txt", "paper.pdf", "photo.png", "sheet.csv", "page.html", "data.json"] {
            XCTAssertFalse(
                MarkdownLinkActivationResolver.launchesCode(URL(fileURLWithPath: "/tmp/\(name)")),
                "\(name) is a document and opens normally"
            )
        }
    }

    func testExecutableFileWithoutAnExtensionLaunchesCode() throws {
        let tool = directory.appendingPathComponent("setup")
        try "#!/bin/sh\necho hi\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

        XCTAssertTrue(MarkdownLinkActivationResolver.launchesCode(tool))
    }

    func testPlainFileWithoutAnExtensionDoesNotLaunchCode() throws {
        let note = directory.appendingPathComponent("LICENSE")
        try "text".write(to: note, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: note.path)

        XCTAssertFalse(MarkdownLinkActivationResolver.launchesCode(note))
    }

    func testWebLinksNeverCountAsLaunchingCode() {
        XCTAssertFalse(MarkdownLinkActivationResolver.launchesCode(URL(string: "https://example.com/setup.sh")!))
    }

    @MainActor
    func testClickingALinkToAnApplicationRevealsItInsteadOfOpeningIt() {
        var opened: [URL] = []
        var revealed: [[URL]] = []
        let container = MarkdownTextViewContainer(
            openURL: { opened.append($0) },
            revealDocumentInFinder: { revealed.append($0) }
        )
        let source = "[Open the calculator](../../../../Applications/Calculator.app)"
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/README.md")
        container.updateText(source)

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "calculator").location))

        XCTAssertTrue(opened.isEmpty, "a link click must not start a program")
        XCTAssertEqual(revealed.count, 1)
        XCTAssertEqual(revealed.first?.first?.lastPathComponent, "Calculator.app")
    }

    @MainActor
    func testClickingALinkToADocumentStillOpensIt() {
        var opened: [URL] = []
        var revealed: [[URL]] = []
        let container = MarkdownTextViewContainer(
            openURL: { opened.append($0) },
            revealDocumentInFinder: { revealed.append($0) }
        )
        let source = "[notes](docs/topic.md)"
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/README.md")
        container.updateText(source)

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "notes").location))

        XCTAssertEqual(opened.map(\.lastPathComponent), ["topic.md"])
        XCTAssertTrue(revealed.isEmpty)
    }
}
