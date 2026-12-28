import AppKit
import EditorKit
import XCTest
@testable import HiMarkdown

/// Links that other documents of the open folder have to a file or folder that gets another
/// name or place there.
final class LinksToMovedFilesTests: HiddenWindowsTestCase {
    private let folder = "Notes"

    override func setUpWithError() throws {
        try super.setUpWithError()
        let key = EditorPreferences.movedLinksPolicyKey, before = UserDefaults.standard.string(forKey: key)
        addTeardownBlock { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func note(_ path: String, _ text: String) throws -> URL { try app.file("\(folder)/\(path)", text) }
    private func place(_ path: String) -> URL { app.url("\(folder)/\(path)") }
    private func text(_ path: String) -> String? { app.text(of: place(path)) }

    /// Shows these documents, the last one in front, with the folder in the sidebar.
    private func open(_ paths: [String]) async throws -> (DocumentWindow, SidebarOutlineView, SidebarActions) {
        let window = try await app.open(
            .files(paths.map { place($0) }, folder: app.folder(app.url(folder))),
            showing: paths.map { ($0 as NSString).lastPathComponent }
        )
        func outline(in view: NSView?) -> SidebarOutlineView? {
            if let list = view as? SidebarOutlineView { return list }
            for part in view?.subviews ?? [] {
                if let list = outline(in: part) { return list }
            }
            return nil
        }
        try await app.wait("the sidebar") { outline(in: window.window?.contentView) != nil }
        let view = try XCTUnwrap(outline(in: window.window?.contentView))
        let list = try XCTUnwrap(view.delegate as? SidebarListController)
        return (window, view, list.actions)
    }

    private func rename(_ path: String, _ name: String, _ actions: SidebarActions) {
        app.newName = name
        actions.rename(place(path))
    }

    private func expect(_ texts: [String: String], _ message: String) async throws {
        try await app.wait(message) { texts.allSatisfy { self.text($0.key) == $0.value } }
    }

    func testClosedOpenAndUnsavedDocumentsFollowARename() async throws {
        let index = "[a](work/Budget.md#food) and [[Budget|money]], not [b](Budget.md)\r\n"
        _ = try note("work/Budget.md", "# Food")
        _ = try note("Index.md", index)
        _ = try note("Open.md", "[a](work/Budget.md)")
        _ = try note("Front.md", "[a](./work/Budget.md)")
        _ = try note("Other.md", "Budget")
        let (window, _, actions) = try await open(["Open.md", "Front.md"])
        try await app.wait("the editor") { try self.app.editor(in: window).string == "[a](./work/Budget.md)" }
        // What is not saved links to it as well.
        app.disk.holdNextSave(of: place("Front.md"), beforeWriting: true)
        try app.type("\n\n[[Budget]]", in: window)
        let other = try FileManager.default.attributesOfItem(atPath: place("Other.md").path)[.modificationDate] as? Date

        app.updateLinks = { _ in .init(updates: true) }
        rename("work/Budget.md", "Money", actions)
        try await app.wait("the question") { !self.app.askedAboutLinks.isEmpty }
        app.disk.letGo(place("Front.md"))
        try await expect([
            "Index.md": "[a](work/Money.md#food) and [[Money|money]], not [b](Budget.md)\r\n",
            "Open.md": "[a](work/Money.md)", "Front.md": "[a](work/Money.md)\n\n[[Money]]"
        ], "every document has the new links")
        XCTAssertEqual(app.askedAboutLinks, ["3 in Notes: Money.md"])
        XCTAssertEqual(window.texts, ["[a](work/Money.md)", "[a](work/Money.md)\n\n[[Money]]"])
        try await app.wait("everything is saved") { window.documents.allSatisfy { !$0.isDirty } }
        XCTAssertEqual(try app.editor(in: window).string, "[a](work/Money.md)\n\n[[Money]]")
        let after = try FileManager.default.attributesOfItem(atPath: place("Other.md").path)[.modificationDate] as? Date
        XCTAssertEqual(after, other, "a document without such a link is not written")
        XCTAssertEqual(app.reports, [])
    }

    func testTheSidebarTakesTheLinksBackAsTheyWere() async throws {
        let index = "[a](<./My plan.md>) [b](My%20plan.md) [[my plan]]"
        let moved = "[a](<work/My%20plan.md>) [b](work/My%20plan.md) [[my plan]]"
        _ = try note("My plan.md", "Plan")
        _ = try note("Index.md", index)
        _ = try note("work/Other.md", "Other")
        let (_, outline, actions) = try await open(["Index.md", "work/Other.md"])
        app.updateLinks = { _ in .init(updates: true) }
        actions.move([place("My plan.md")], place("work"))
        try await expect(["Index.md": moved], "the link has followed")
        for _ in 0..<2 {
            outline.undo(nil)
            try await expect(["Index.md": index], "the link is as it was")
            outline.redo(nil)
            try await expect(["Index.md": moved], "the link has followed again")
        }
        // What somebody has written since then stays.
        try (moved + " More").write(to: place("Index.md"), atomically: true, encoding: .utf8)
        outline.undo(nil)
        try await expect(
            ["Index.md": "[a](<My%20plan.md>) [b](My%20plan.md) [[my plan]] More"], "only the links go back"
        )
        XCTAssertEqual(app.askedAboutLinks, ["1 in Notes: My plan.md"], "one question")
        XCTAssertEqual(app.reports, [])
    }

    func testNoIsAnAnswerForTheWayBackToo() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "[[Budget]]")
        let (_, outline, actions) = try await open(["Budget.md", "Index.md"])
        rename("Budget.md", "Money", actions)
        try await app.wait("the question") { self.app.askedAboutLinks == ["1 in Notes: Money.md"] }
        try (text("Index.md")! + " [[Money]]").write(to: place("Index.md"), atomically: true, encoding: .utf8)
        outline.undo(nil)
        XCTAssertTrue(app.exists(place("Budget.md")))
        try await app.waitForDebounce()
        XCTAssertEqual(text("Index.md"), "[[Budget]] [[Money]]")
        XCTAssertEqual(app.askedAboutLinks.count, 1)
    }

    func testSeveralFilesAreOneQuestion() async throws {
        for name in ["One", "Two", "Three"] { _ = try note("\(name).md", name) }
        _ = try note("Index.md", "[1](One.md) [2](Two.md) [3](Three.md) ![4](map.png)")
        _ = try note("map.png", "")
        _ = try note("work/Other.md", "[3](../Three.md)")
        let (_, outline, actions) = try await open(["Index.md", "work/Other.md"])
        app.updateLinks = { _ in .init(updates: true) }
        actions.move(["One.md", "Two.md", "map.png"].map { place($0) }, place("work"))
        try await expect(
            ["Index.md": "[1](work/One.md) [2](work/Two.md) [3](Three.md) ![4](work/map.png)"], "all have followed"
        )
        XCTAssertEqual(app.askedAboutLinks, ["1 in Notes: One.md, Two.md, map.png"])
        outline.undo(nil)
        try await expect(["Index.md": "[1](One.md) [2](Two.md) [3](Three.md) ![4](map.png)"], "all are back")
        XCTAssertEqual(app.askedAboutLinks.count, 1)
    }

    /// The second one waits until the links of the first one have followed.
    func testSeveralChangesAreTakenBackQuickly() async throws {
        for name in ["Plan", "Budget", "Notes"] { _ = try note("\(name).md", name) }
        _ = try note("Index.md", "[[Budget]] [[Notes]]")
        let (_, outline, actions) = try await open(["Plan.md", "Index.md"])
        app.updateLinks = { _ in .init(updates: true) }
        rename("Budget.md", "Money", actions)
        try await expect(["Index.md": "[[Money]] [[Notes]]"], "the link has followed")
        app.updateLinks = { _ in .init(updates: false) }
        rename("Notes.md", "Words", actions)
        try await app.wait("the question") { self.app.askedAboutLinks.count == 2 }
        // Nothing links to this one.
        rename("Plan.md", "Journey", actions)
        try await app.waitForDebounce()

        for _ in 0..<2 {
            for _ in 0..<3 { outline.undo(nil) }
            try await app.wait("all are back") {
                ["Plan.md", "Budget.md", "Notes.md"].allSatisfy { self.app.exists(self.place($0)) }
            }
            try await expect(["Index.md": "[[Budget]] [[Notes]]"], "the link that has followed goes back")
            for _ in 0..<3 { outline.redo(nil) }
            try await app.wait("all have their new names") {
                ["Journey.md", "Money.md", "Words.md"].allSatisfy { self.app.exists(self.place($0)) }
            }
            try await expect(["Index.md": "[[Money]] [[Notes]]"], "the other one stays as somebody has decided")
        }
        XCTAssertEqual(app.askedAboutLinks.count, 2)
        XCTAssertEqual(app.reports, [])
    }

    func testAnAnswerCountsForWhatHasMovedUntilThen() async throws {
        for name in ["Plan", "Notes"] { _ = try note("\(name).md", name) }
        _ = try note("Index.md", "[[Notes]]")
        let (_, _, actions) = try await open(["Index.md"])
        app.updateLinks = { _ in
            // Nothing links to this one, which moves right after the answer.
            DispatchQueue.main.async { self.rename("Plan.md", "Journey", actions) }
            return .init(updates: false)
        }
        rename("Notes.md", "Words", actions)
        try await app.wait("both have moved") {
            ["Journey.md", "Words.md"].allSatisfy { self.app.exists(self.place($0)) }
        }
        try await app.waitForDebounce()
        XCTAssertEqual(app.askedAboutLinks, ["1 in Notes: Words.md"])
        XCTAssertEqual(text("Index.md"), "[[Notes]]")
    }

    func testTheTextInFrontKeepsItsCaretAndItsUndoHistory() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "First\n\n[b](Budget.md) and [[Budget]] here\n\nLast")
        let (window, _, actions) = try await open(["Index.md"])
        try await app.wait("the editor") { try self.app.editor(in: window).string.hasSuffix("Last") }
        let editor = try app.editor(in: window)
        editor.setSelectedRange((editor.string as NSString).range(of: "First"))
        editor.insertText("Start", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        editor.setSelectedRange((editor.string as NSString).range(of: "here"))
        app.updateLinks = { _ in .init(updates: true) }
        rename("Budget.md", "Travel costs", actions)
        let followed = "Start\n\n[b](Travel%20costs.md) and [[Travel costs]] here\n\nLast"
        try await expect(["Index.md": followed], "the links have followed")
        XCTAssertEqual(editor.string, followed)
        XCTAssertEqual(editor.selectedRange(), (followed as NSString).range(of: "here"))
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, "Start\n\n[b](Budget.md) and [[Budget]] here\n\nLast")
        XCTAssertEqual(editor.selectedRange(), (editor.string as NSString).range(of: "here"))
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, "First\n\n[b](Budget.md) and [[Budget]] here\n\nLast")
        editor.undoManager?.redo()
        editor.undoManager?.redo()
        XCTAssertEqual(editor.string, followed)
    }

    /// The tab knows the file by the address of the link that has opened it.
    func testADocumentThatIsOpenWithOtherCapitals() async throws {
        try XCTSkipUnless(app.directory.isOnVolumeIgnoringCase)
        _ = try note("Work/Budget.md", "Budget")
        _ = try note("Index.md", "[[Budget]] [[work/budget]] [b](Work/Budget.md)")
        _ = try note("Work/Other.md", "[b](Budget.md)")
        let (window, _, _) = try await open(["Index.md", "work/budget.md"])
        app.updateLinks = { _ in .init(updates: true) }
        app.newName = "Money"
        app.command(.renameHiMarkdownDocument, in: window)
        try await expect([
            "Index.md": "[[Money]] [[Work/Money]] [b](Work/Money.md)", "Work/Other.md": "[b](Money.md)"
        ], "the links have the names of the disk")
    }

    /// Each document moves while the links to the one before have not followed yet.
    func testDocumentsThatMoveOneAfterTheOther() async throws {
        _ = try note("a/One.md", "[2](Two.md)")
        _ = try note("a/Two.md", "[1](One.md)")
        _ = try note("Index.md", "[1](a/One.md) [2](a/Two.md)")
        _ = try note("work/Other.md", "Other")
        let (_, _, actions) = try await open(["Index.md", "work/Other.md"])
        app.updateLinks = { _ in .init(updates: true) }
        actions.move([place("a/One.md")], place("work"))
        actions.move([place("a/Two.md")], place("work"))
        try await expect([
            "Index.md": "[1](work/One.md) [2](work/Two.md)", "work/One.md": "[2](Two.md)", "work/Two.md": "[1](One.md)"
        ], "all links lead to the last places")
        XCTAssertEqual(app.reports, [])
    }

    func testAFileThatIsBackAtOnceNeedsNoQuestion() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "[[Budget]] [b](Budget.md)")
        _ = try note("work/Other.md", "Other")
        let (_, outline, actions) = try await open(["Index.md", "work/Other.md"])
        app.updateLinks = { _ in .init(updates: true) }
        rename("Budget.md", "Money", actions)
        outline.undo(nil)
        try await app.waitForDebounce()
        XCTAssertEqual(app.askedAboutLinks, [])
        // Moved twice, it is asked about once.
        rename("Budget.md", "Money", actions)
        actions.move([place("Money.md")], place("work"))
        try await expect(["Index.md": "[[Money]] [b](work/Money.md)"], "the links lead to the last place")
        XCTAssertEqual(app.askedAboutLinks, ["1 in Notes: Money.md"])
    }

    func testADocumentThatChangesDuringTheQuestionKeepsWhatIsNew() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "[[Budget]]")
        _ = try note("Gone.md", "[[Budget]]")
        let (_, _, actions) = try await open(["Budget.md", "Index.md"])
        let index = place("Index.md"), gone = place("Gone.md")
        app.updateLinks = { _ in
            try? Data("[[Budget]] and more".utf8).write(to: index)
            try? FileManager.default.removeItem(at: gone)
            return .init(updates: true)
        }
        rename("Budget.md", "Money", actions)
        try await expect(["Index.md": "[[Money]] and more"], "the new text has the new link")
        XCTAssertFalse(app.exists(gone), "a deleted document does not return")
        XCTAssertEqual(app.reports, [])
    }

    func testADocumentThatCannotBeChangedIsReported() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "[[Budget]]")
        let bytes = Data([UInt8]("[b](Budget.md) caf".utf8) + [0xE9])
        try FileManager.default.createDirectory(at: place("locked"), withIntermediateDirectories: true)
        try bytes.write(to: place("Latin.md"))
        let locked = try note("locked/Note.md", "[[Budget]]")
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place("locked").path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: self.place("locked").path) }
        let (_, _, actions) = try await open(["Budget.md", "Index.md"])
        app.updateLinks = { _ in .init(updates: true) }
        rename("Budget.md", "Money", actions)
        try await app.wait("the report") { self.app.reports.count == 1 }
        XCTAssertTrue(app.reports[0].contains("Latin.md") && app.reports[0].contains("Note.md"), app.reports[0])
        XCTAssertEqual(text("Index.md"), "[[Money]]")
        XCTAssertEqual(app.text(of: locked), "[[Budget]]")
        XCTAssertEqual(try Data(contentsOf: place("Latin.md")), bytes)
    }

    func testMoveToAndADocumentInAnotherWindow() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "[b](Budget.md)")
        _ = try note("work/Other.md", "[b](../Budget.md)")
        let (window, _, _) = try await open(["Index.md", "Budget.md"])
        let second = try await app.open(.files([place("work/Other.md")]), showing: ["Other.md"])
        app.updateLinks = { _ in .init(updates: true) }
        app.newFolder = place("work")
        app.command(.moveHiMarkdownDocument, in: window)
        try await expect(
            ["Index.md": "[b](work/Budget.md)", "work/Other.md": "[b](Budget.md)"], "the links have followed"
        )
        XCTAssertEqual(second.texts, ["[b](Budget.md)"])
        XCTAssertEqual(second.active?.isDirty, false)
        XCTAssertEqual(app.askedAboutLinks, ["2 in Notes: Budget.md"])

        // Links cannot lead out of the folder by themselves, so nobody is asked.
        try FileManager.default.createDirectory(at: app.url("Elsewhere"), withIntermediateDirectories: true)
        app.newFolder = app.url("Elsewhere")
        app.command(.moveHiMarkdownDocument, in: window)
        try await app.wait("it is elsewhere") { self.app.exists(self.app.url("Elsewhere/Budget.md")) }
        try await app.waitForDebounce()
        XCTAssertEqual(text("Index.md"), "[b](work/Budget.md)")
        XCTAssertEqual(app.askedAboutLinks.count, 1)
    }

    func testTheSettingAnswersForThePerson() async throws {
        _ = try note("Budget.md", "Budget")
        _ = try note("Index.md", "[[Budget]]")
        let (_, outline, actions) = try await open(["Budget.md", "Index.md"])
        app.updateLinks = { _ in .init(updates: true, isForever: true) }
        rename("Budget.md", "Money", actions)
        try await expect(["Index.md": "[[Money]]"], "the link has followed")
        XCTAssertEqual(EditorPreferences.movedLinksPolicy(), .update)
        rename("Money.md", "Costs", actions)
        try await expect(["Index.md": "[[Costs]]"], "the next one follows without a question")

        UserDefaults.standard.set(MovedLinksPolicy.leave.rawValue, forKey: EditorPreferences.movedLinksPolicyKey)
        rename("Costs.md", "Sums", actions)
        try await app.waitForDebounce()
        XCTAssertEqual(text("Index.md"), "[[Costs]]")
        // The way back does what was done before, and so does the way there.
        outline.undo(nil)
        outline.undo(nil)
        try await expect(["Index.md": "[[Money]]"], "the link goes back with the file")
        UserDefaults.standard.set(MovedLinksPolicy.update.rawValue, forKey: EditorPreferences.movedLinksPolicyKey)
        outline.redo(nil)
        try await expect(["Index.md": "[[Costs]]"], "the link goes with the file")
        outline.redo(nil)
        try await app.wait("the last name") { self.app.exists(self.place("Sums.md")) }
        try await app.waitForDebounce()
        XCTAssertEqual(text("Index.md"), "[[Costs]]")
        XCTAssertEqual(app.askedAboutLinks.count, 1)
    }

    /// Links by name in the folder that moves change with it, and the relative ones have
    /// followed before.
    func testDocumentsOfAMovedFolder() async throws {
        _ = try note("trip/Plan.md", "[[trip/Packing]] [out](../Index.md) [in](Packing.md)")
        _ = try note("trip/Packing.md", "[[Index]]")
        _ = try note("other/Packing.md", "Another")
        _ = try note("Index.md", "[p](trip/Plan.md) [[trip/Packing]] ![m](trip/map.png)")
        _ = try note("trip/map.png", "")
        let (window, outline, actions) = try await open(["trip/Plan.md", "Index.md"])
        app.updateLinks = { _ in .init(updates: true) }
        rename("trip", "journey", actions)
        try await expect([
            "journey/Plan.md": "[[journey/Packing]] [out](../Index.md) [in](Packing.md)",
            "Index.md": "[p](journey/Plan.md) [[journey/Packing]] ![m](journey/map.png)"
        ], "both have the new links")
        XCTAssertEqual(app.askedAboutLinks, ["2 in Notes: journey"])
        XCTAssertEqual(window.texts, [text("journey/Plan.md"), text("Index.md")])
        XCTAssertTrue(window.documents.allSatisfy { !$0.isDirty })
        outline.undo(nil)
        try await expect([
            "trip/Plan.md": "[[trip/Packing]] [out](../Index.md) [in](Packing.md)",
            "Index.md": "[p](trip/Plan.md) [[trip/Packing]] ![m](trip/map.png)"
        ], "both are as they were")
        XCTAssertEqual(app.reports, [])
    }
}
