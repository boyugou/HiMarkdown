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
        XCTAssertEqual(window.documents.map(\.displayName), ["Index.md", "budget.md"])
        XCTAssertFalse(app.exists(app.url("root/travel/Budget.md")))
    }

    func testANewPageIsMadeBesideTheDocumentOnce() async throws {
        let index = try app.file("root/travel/Index.md", "[[Version 2.1]]")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        try app.follow("Version 2.1", in: window)
        XCTAssertEqual(window.names, ["Index.md", "Version 2.1.md"])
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
        XCTAssertEqual(window.active?.text, "From another app")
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
            XCTAssertEqual(window.active?.text, page, link)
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
        XCTAssertEqual(window.active?.text, "All projects")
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
        XCTAssertEqual(one.active?.text, "First")
        XCTAssertEqual(two.names, ["Index.md"])
    }

    func testWithoutAFolderNothingIsMadeAndThePersonIsTold() async throws {
        let index = try app.file("root/Index.md", "[[New]] [[Other]]"), other = try app.file("root/Other.md", "Other")
        let window = try await app.open(.files([index]), showing: ["Index.md"])
        try app.follow("New", in: window)
        XCTAssertFalse(app.exists(app.url("root/New.md")))
        XCTAssertEqual(app.reports.count, 1)
        try app.follow("Other", in: window)
        XCTAssertEqual(window.active?.fileURL?.path, other.path)
        try app.follow("map.png", in: window)
        XCTAssertEqual(app.reports.count, 2, "a missing picture")
        XCTAssertFalse(app.exists(app.url("root/map.png")))
    }
}
