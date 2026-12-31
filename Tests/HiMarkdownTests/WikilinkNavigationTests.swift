import AppKit
import EditorKit
import XCTest
@testable import HiMarkdown

/// A click on `[[Page]]` in a window with a folder.
final class WikilinkNavigationTests: HiddenWindowsTestCase {
    private func files(in folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: app.url(folder).path).sorted()
    }

    func testThePageOfAnotherFolderOpensAndNoEmptyFileIsMade() async throws {
        let index = try app.file("root/travel/Index.md", "[[Budget]]")
        _ = try app.file("root/work/budget.md", "# Budget\n\n## Food\n")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        try app.follow("Budget#Food", in: window)
        try await app.wait("Budget is open") { window.names == ["Index.md", "budget.md"] }
        try await app.wait("the first heading is skipped") {
            let editor = try self.app.editor(in: window)
            let heading = (editor.string as NSString).range(of: "## Food")
            return NSLocationInRange(editor.selectedRange().location, heading)
        }
        XCTAssertFalse(app.exists(app.url("root/travel/Budget.md")))
    }

    func testFollowingALinkLeavesTheCurrentEditorAvailableDuringASlowRead() async throws {
        let source = "[[Plan#Time]]"
        let index = try app.file("root/Index.md", source)
        let plan = try app.file("root/Plan.md", "# Plan\n\n## Time\n\nNoon")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        app.disk.holdNextLoad(of: plan)
        defer { app.disk.letGo(plan) }
        try app.follow("Plan#Time", in: window)
        try await app.wait("the link is being read") { self.app.disk.isWaiting(for: plan) }
        try app.type(" tomorrow", in: window)
        app.disk.letGo(plan)
        try await app.wait("Plan is open in another tab") { window.names == ["Index.md", "Plan.md"] }
        XCTAssertEqual(window.active?.text, source + " tomorrow")
        let editor = try app.editor(in: window)
        XCTAssertEqual(editor.string, source + " tomorrow")
        XCTAssertEqual(editor.selectedRange().location, editor.string.utf16.count)

        app.command(.switchToNextHiMarkdownTab, in: window)
        try await app.wait("the later visit lands on Time") {
            let target = try self.app.editor(in: window)
            let heading = (target.string as NSString).range(of: "## Time")
            return NSLocationInRange(target.selectedRange().location, heading)
        }
        let target = try app.editor(in: window)
        let place = NSRange(location: target.string.utf16.count, length: 0)
        target.setSelectedRange(place)
        app.command(.switchToNextHiMarkdownTab, in: window)
        try await app.wait("the original text stays active") { window.active?.displayName == "Index.md" }
        _ = try app.editor(in: window)
        app.command(.switchToNextHiMarkdownTab, in: window)
        try await app.wait("returning to the new tab") { window.active?.displayName == "Plan.md" }
        XCTAssertEqual(try app.editor(in: window).selectedRange(), place)
    }

    func testANewPageIsMadeBesideTheDocumentOnce() async throws {
        let index = try app.file("root/travel/Index.md", "[[Version 2.1]]")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        try app.follow("Version 2.1", in: window)
        try await app.wait("the new tab opens") { window.names == ["Index.md", "Version 2.1.md"] }
        XCTAssertEqual(app.text(of: app.url("root/travel/Version 2.1.md")), "")
        try app.follow("plans/Next", in: window)
        XCTAssertEqual(app.text(of: app.url("root/travel/plans/Next.md")), "")
        XCTAssertEqual(app.reports, [])
    }

    /// The list of the sidebar is older than the disk for a moment.
    func testAFileThatAnotherAppHasJustMadeKeepsItsText() async throws {
        let index = try app.file("root/Index.md", "[[New]] [[sub/New]]")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        _ = try app.file("root/New.md", "From another app")
        try app.follow("New", in: window)
        try await app.wait("the existing page appears") { window.active?.text == "From another app" }
        XCTAssertEqual(app.text(of: app.url("root/New.md")), "From another app")
    }

    func testANoteIsFoundByTheTitleThatGaveItsName() async throws {
        let index = try app.file("root/travel/Index.md", "Links")
        for name in ["Issue #12", "Meeting Budget 10 12", "NET", "Issue"] { _ = try app.file(
            "root/work/\(name).md",
            name
        ) }
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        for (link, page) in [
            ("Issue #12", "Issue #12"), ("Meeting: Budget 10/12", "Meeting Budget 10 12"), (".NET", "NET"),
            ("Issue#Part", "Issue")
        ] {
            try app.follow(link, in: window)
            try await app.wait("the page for \(link)") { window.active?.text == page }
        }
        XCTAssertEqual(try files(in: "root/travel"), ["Index.md"])
        try app.follow("Plan: May", in: window)
        XCTAssertEqual(try files(in: "root/work"), [
            "Issue #12.md", "Issue.md", "Meeting Budget 10 12.md", "NET.md", "Plan May.md"
        ])
    }

    func testAFolderWithTheNameOfThePageIsNotOpened() async throws {
        let index = try app.file("root/Index.md", "[[Projects]]")
        _ = try app.file("root/Projects/Projects.md", "All projects")
        _ = try app.file("root/Ideas/One.md", "")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        try app.follow("Ideas", in: window)
        XCTAssertTrue(app.exists(app.url("root/Ideas.md")))
        try app.follow("Projects", in: window)
        try await app.wait("the file inside the folder opens") { window.active?.text == "All projects" }
    }

    func testANewPageGoesIntoAnEmptyFolderAtTheTop() async throws {
        let index = try app.file("root/Journal/Today.md", "[[projects/Idea]]")
        try FileManager.default.createDirectory(at: app.url("root/Projects"), withIntermediateDirectories: true)
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Today.md"])
        try app.follow("Projects/Idea", in: window)
        XCTAssertTrue(app.exists(app.url("root/Projects/Idea.md")))
        XCTAssertEqual(try files(in: "root/Journal"), ["Today.md"])
    }

    /// A ⌘-click does not bring a window to the front.
    func testTheWindowWithTheLinkFollowsIt() async throws {
        let first = try app.file("one/Index.md", "[[Plan]]"), second = try app.file("two/Index.md", "[[Plan]]")
        _ = try app.file("one/sub/Plan.md", "First"); _ = try app.file("two/sub/Plan.md", "Second")
        let one = try await app.open(.files([first], folder: app.folder(app.url("one"))), showing: ["Index.md"])
        let two = try await app.open(.files([second], folder: app.folder(app.url("two"))), showing: ["Index.md"])
        app.use(two)
        try app.follow("Plan", in: one)
        try await app.wait("the originating window follows its link") { one.active?.text == "First" }
        XCTAssertEqual(two.names, ["Index.md"])
    }

    func testWithoutAFolderNothingIsMadeAndThePersonIsTold() async throws {
        let index = try app.file("root/Index.md", "[[New]] [[Other]]"), other = try app.file("root/Other.md", "Other")
        let window = try await app.open(.files([index]), showing: ["Index.md"])
        try app.follow("New", in: window)
        XCTAssertFalse(app.exists(app.url("root/New.md")))
        XCTAssertEqual(app.reports.count, 1)
        try app.follow("Other", in: window)
        try await app.wait("the existing file opens") { window.active?.fileURL?.path == other.path }
        try app.follow("map.png", in: window)
        XCTAssertEqual(app.reports.count, 2, "a missing picture")
        XCTAssertFalse(app.exists(app.url("root/map.png")))
    }
}
