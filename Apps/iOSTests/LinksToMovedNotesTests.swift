import EditorKit
import PlatformKit
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Links in other notes follow a note, picture or folder that gets another name or place.
@MainActor
final class LinksToMovedNotesTests: NotesTestCase {
    private var questions: [String] = []
    private var before = MovedLinksPolicy.ask

    override func setUp() async throws {
        try await super.setUp()
        before = EditorPreferenceStore.movedLinks
        EditorPreferenceStore.movedLinks = .ask
        answer(.update)
    }

    override func tearDown() async throws {
        EditorPreferenceStore.movedLinks = before
        try await super.tearDown()
    }

    private var browser: MyFilesViewController { workspace.split.rootBrowser }

    private func answer(_ answer: MovedNotes.Answer) {
        workspace.split.movedNotes.ask = { [weak self] title, message in
            self?.questions.append("\(title) \(message)")
            return answer
        }
    }

    private func text(_ name: String) -> String? {
        try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
    }

    private func item(_ name: String) -> MyFilesItem {
        let url = root.appendingPathComponent(name)
        return MyFilesItem(
            url: url, isDirectory: url.pathExtension.isEmpty, modifiedDate: .distantPast, size: 0
        )
    }

    func testLinksFollowARenameAlsoInTheOpenNote() async throws {
        try write("# Food", to: "work/Budget.md")
        try write("[b](work/Budget.md#food) ![m](map.png)\r\n[[Budget|money]]\r\n", to: "Index.md")
        let utf16 = Data([0xFF, 0xFE]) + "[b](work/Budget.md)\r\n".data(using: .utf16LittleEndian)!
        try utf16.write(to: root.appendingPathComponent("Windows.md"))
        try write("Budget", to: "Other.md")
        let editor = try await open("Open.md", "Before\n\n[[Budget]]\n\nAfter")
        let text = editor.controller.textView
        XCTAssertTrue(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: (editor.controller.source as NSString).length, length: 0)
        text.insertText("wards")

        browser.rename(item("work/Budget.md"), to: "Money")
        try await waitFor { self.text("Index.md") == "[b](work/Money.md#food) ![m](map.png)\r\n[[Money|money]]\r\n" }
        try await waitFor { editor.controller.source == "Before\n\n[[Money]]\n\nAfterwards" }
        XCTAssertEqual(text.selectedRange.location, (editor.controller.source as NSString).length)
        XCTAssertEqual(
            try Data(contentsOf: root.appendingPathComponent("Windows.md")),
            Data([0xFF, 0xFE]) + "[b](work/Money.md)\r\n".data(using: .utf16LittleEndian)!
        )
        XCTAssertEqual(questions, [
            String(format: L("Update the links to “%@”?"), "Money") + " "
                + String(format: L("%d documents have links to update."), 3)
        ])
        XCTAssertNil(editor.presentedViewController)
        try await waitFor { self.text("Open.md") == "Before\n\n[[Money]]\n\nAfterwards" }
    }

    func testPicturesAndFoldersThatAreMovedTogether() async throws {
        try write("", to: "map.png")
        try write("[i](../Index.md) [[trip/Plan]]", to: "trip/Plan.md")
        try write("![m](map.png) [p](trip/Plan.md) [[trip/Plan]]", to: "Index.md")
        try write("", to: "archive/Old.md")
        browser.moveItems([item("map.png"), item("trip")], into: root.appendingPathComponent("archive"))
        try await waitFor { self.text("Index.md") == "![m](archive/map.png) [p](archive/trip/Plan.md) [[trip/Plan]]" }
        XCTAssertEqual(text("archive/trip/Plan.md"), "[i](../../Index.md) [[trip/Plan]]")
        XCTAssertEqual(questions.count, 1)
    }

    /// Its own links to itself have not changed with a new name.
    func testLinksOfARenamedFolderToItself() async throws {
        try write("[r](../trip/Route.md) [b](../Budget.md)", to: "trip/Plan.md")
        try write("[me](Route.md#part)", to: "trip/Route.md")
        try write("", to: "Budget.md")
        browser.rename(item("trip"), to: "journey")
        try await waitFor { self.text("journey/Plan.md") == "[r](Route.md) [b](../Budget.md)" }
        browser.rename(item("journey/Route.md"), to: "Way")
        try await waitFor { self.text("journey/Way.md") == "[me](Way.md#part)" }
        try await waitFor { self.text("journey/Plan.md") == "[r](Way.md) [b](../Budget.md)" }
    }

    /// The next change waits for the links, and the note with them has the right ones at its new place.
    func testChangesThatFollowQuickly() async throws {
        try write("", to: "work/Budget.md")
        try write("[b](work/Budget.md)", to: "Index.md")
        try write("", to: "archive/Old.md")
        browser.rename(item("work/Budget.md"), to: "Money")
        browser.moveItems([item("Index.md")], into: root.appendingPathComponent("archive"))
        browser.rename(item("work"), to: "home")
        try await waitFor { self.text("archive/Index.md") == "[b](../home/Money.md)" }
    }

    private func waitForRename(to name: String) async throws {
        let destination = root.appendingPathComponent(name)
        try await waitFor { FileManager.default.fileExists(atPath: destination.path) }
        // The file appears on disk before the browser registers its move
        // on the main actor. Join that turn before checking the link queue.
        await FileMoves.shared.inTurn {}
        try await waitFor { !FileMoves.shared.moves(in: MyFilesStore.documentsRoot).concernLinks }
    }

    func testTheAnswerAndTheSetting() async throws {
        try write("", to: "Budget.md")
        try write("[[Budget]]", to: "Index.md")
        answer(.leave)
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { questions.count == 1 }
        browser.rename(item("Money.md"), to: "Budget")
        // Start the next question after the return trip. Rapid changes
        // coalesce, and moving there and back needs no link rewrite.
        try await waitForRename(to: "Budget.md")
        XCTAssertEqual(text("Index.md"), "[[Budget]]")

        answer(.always)
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { self.text("Index.md") == "[[Money]]" }
        XCTAssertEqual(EditorPreferenceStore.movedLinks, .update)
        XCTAssertEqual(questions.count, 2)
        browser.rename(item("Money.md"), to: "Costs")
        try await waitFor { self.text("Index.md") == "[[Costs]]" }
        XCTAssertEqual(questions.count, 2)

        EditorPreferenceStore.movedLinks = .leave
        browser.rename(item("Costs.md"), to: "Sums")
        try await waitForRename(to: "Sums.md")
        XCTAssertEqual(text("Index.md"), "[[Costs]]")
        XCTAssertEqual(questions.count, 2)
    }

    func testTheTitleInTheBarRenamesWithTheLinks() async throws {
        try write("[b](Budget.md)", to: "Index.md")
        let editor = try await open("Budget.md", "[me](Budget.md#food) [i](Index.md)")
        editor.navigationItem(editor.navigationItem, didEndRenamingWith: "Money")
        try await waitFor { self.text("Index.md") == "[b](Money.md)" }
        XCTAssertEqual(openName, "Money.md")
        XCTAssertEqual(editor.controller.source, "[me](Money.md#food) [i](Index.md)")
        try await waitFor { self.text("Money.md") == editor.controller.source }
    }

    /// Other files change until the test calls the result.
    private func anotherChange() async throws -> @MainActor () async -> Void {
        var end: CheckedContinuation<Void, Never>?
        let change = Task { await FileMoves.shared.inTurn { await withCheckedContinuation { end = $0 } } }
        try await waitFor { end != nil }
        return {
            end?.resume()
            await change.value
        }
    }

    func testTextInATableCellStaysWhenTheNoteGetsItsName() async throws {
        let table = "| Name | Value |\n| --- | --- |\n| Café | 1 |\n\n"
        let editor = try await open("Budget.md", table + "[me](Budget.md#food)")
        let end = try await anotherChange()
        editor.navigationItem(editor.navigationItem, didEndRenamingWith: "Money")
        let cell = try XCTUnwrap(
            editor.controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0)
        )
        XCTAssertTrue(
            editor.controller.beginTableCellEdit(at: CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY))
        )
        try XCTUnwrap(editor.controller.activeCellField).text = "Tea"
        await end()
        let text = table.replacingOccurrences(of: "Café", with: "Tea") + "[me](Money.md#food)"
        try await waitFor { editor.controller.source == text }
        try await waitFor { self.text("Money.md") == text }
    }

    /// The title has rested long enough, and then the note closes. It gets its name once.
    func testANewNoteThatWaitsTwiceForItsName() async throws {
        let editor = try await open("Untitled.md", "")
        editor.controller.textView.insertText("# Kyoto")
        let end = try await anotherChange()
        let naming = Task { await editor.takeNameFromTitle() }
        try await waitFor { editor.renaming != nil }
        workspace.split.closeCurrentDocument()
        try await waitFor { self.text("Untitled.md") == "# Kyoto" }
        await end()
        await naming.value
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
        XCTAssertEqual(files, ["Kyoto.md"])
    }

    /// The name from the list counts, and not the title that waited before it.
    func testANoteThatWaitsForItsNameIsRenamedInTheList() async throws {
        let editor = try await open("Untitled.md", "")
        editor.controller.textView.insertText("# Kyoto")
        let end = try await anotherChange()
        let naming = Task { await editor.takeNameFromTitle() }
        try await waitFor { editor.renaming != nil }
        browser.rename(item("Untitled.md"), to: "Journey")
        await end()
        await naming.value
        try await waitFor { self.openName == "Journey.md" }
        XCTAssertEqual(files, ["Journey.md"])
        XCTAssertEqual(text("Journey.md"), "# Kyoto")
    }

    /// The new name was typed just before, and the note closes with it.
    func testANoteThatClosesWhileItsNewNameWaits() async throws {
        let editor = try await open("Budget.md", "[me](Budget.md#food)")
        let end = try await anotherChange()
        editor.navigationItem(editor.navigationItem, didEndRenamingWith: "Money")
        workspace.split.closeCurrentDocument()
        await end()
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
        XCTAssertEqual(files, ["Money.md"])
        XCTAssertEqual(text("Money.md"), "[me](Money.md#food)")
    }

    /// The only note with a link is on its way to another folder while the app looks for links.
    func testANoteThatMovesDuringTheSearch() async throws {
        try write("", to: "Budget.md")
        try write("[b](../Budget.md)", to: "archive/Index.md")
        let archive = root.appendingPathComponent("archive")
        let away = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.moveItem(at: archive, to: away)
        defer { try? FileManager.default.removeItem(at: away) }

        browser.rename(item("Budget.md"), to: "Money")
        workspace.split.changeFiles([item("Index.md")]) { complete in
            Task {
                try await Task.sleep(for: .milliseconds(500))
                try FileManager.default.moveItem(at: away, to: archive)
                complete([(self.item("Index.md"), archive.appendingPathComponent("Index.md"))])
            }
        }
        try await waitFor { self.text("archive/Index.md") == "[b](../Money.md)" }
    }

    /// The question about the first change has no answer when Settings gets one for both.
    func testLinksStayWhenSettingsSayingSoComesAfterTheQuestion() async throws {
        try write("", to: "Budget.md")
        try write("", to: "Plan.md")
        try write("[b](Budget.md) [p](Plan.md)", to: "Index.md")
        let notes = workspace.split.movedNotes
        notes.ask = { [weak notes] in await notes?.askInAlert(title: $0, message: $1) ?? .leave }
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { workspace.split.presentedViewController is UIAlertController }
        EditorPreferenceStore.movedLinks = .leave
        browser.rename(item("Plan.md"), to: "Route")
        try await waitFor { workspace.split.presentedViewController == nil }
        try await waitFor { !FileMoves.shared.moves(in: MyFilesStore.documentsRoot).concernLinks }
        XCTAssertEqual(text("Index.md"), "[b](Budget.md) [p](Plan.md)")
    }

    /// Notes can take a while to come from the cloud before they move.
    func testAChangeThatPreparesHoldsUpNoOther() async throws {
        try write("", to: "Slow.md")
        try write("", to: "Budget.md")
        var ready: CheckedContinuation<Void, Never>?, hasChanged = false
        workspace.split.changeFiles([item("Slow.md")], after: {
            await withCheckedContinuation { ready = $0 }
        }, perform: { complete in
            hasChanged = true
            complete([])
        })
        try await waitFor { ready != nil }
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { self.files == ["Money.md", "Slow.md"] }
        XCTAssertFalse(hasChanged)
        ready?.resume()
        try await waitFor { hasChanged }
    }

    func testAFolderInsideAnotherOneAsksNoSecondTime() async throws {
        try write("", to: "Budget.md")
        try write("[b](Budget.md)", to: "Index.md")
        try workspace.locations.add(root)
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { self.text("Index.md") == "[b](Money.md)" }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(questions.count, 1)
    }

    /// The text is safe before the note waits for another change of files.
    func testANewNoteIsSavedBeforeItWaitsForItsName() async throws {
        let editor = try await open("Untitled.md", "")
        editor.controller.textView.insertText("# Kyoto\n\n[me](Untitled.md#kyoto)")
        let end = try await anotherChange()
        workspace.split.closeCurrentDocument()
        try await waitFor { self.text("Untitled.md") == "# Kyoto\n\n[me](Untitled.md#kyoto)" }
        await end()
        try await waitFor { self.text("Kyoto.md") == "# Kyoto\n\n[me](Kyoto.md#kyoto)" }
        XCTAssertNil(text("Untitled.md"))
    }

    /// A question in one window holds nothing up in another one, where a new question then
    /// stands for both changes.
    func testAChangeInAnotherWindow() async throws {
        try write("", to: "Budget.md")
        try write("", to: "Plan.md")
        try write("[b](Budget.md) [p](Plan.md)", to: "Index.md")
        let first = workspace.split.movedNotes
        first.ask = { [weak first] in await first?.askInAlert(title: $0, message: $1) ?? .leave }
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { workspace.split.presentedViewController is UIAlertController }

        let second = try TestWorkspace(locations: workspace.locations)
        defer { second.window.isHidden = true }
        var asked: [String] = []
        second.split.movedNotes.ask = { title, _ in
            asked.append(title)
            return .update
        }
        second.split.rootBrowser.rename(item("Plan.md"), to: "Route")
        try await waitFor { self.text("Index.md") == "[b](Money.md) [p](Route.md)" }
        XCTAssertEqual(asked, [L("Update the links to the moved files?")])
        try await waitFor { workspace.split.presentedViewController == nil }
    }

    /// It has a link that is not saved yet.
    func testANoteThatIsOpenInAnotherWindow() async throws {
        try write("", to: "Budget.md")
        try write("Text", to: "Open.md")
        let other = try TestWorkspace(locations: workspace.locations)
        defer { other.window.isHidden = true }
        let url = root.appendingPathComponent("Open.md")
        other.split.openDocument(url)
        try await waitFor { other.split.openEditor(for: url)?.isDocumentReady == true }
        let editor = try XCTUnwrap(other.split.openEditor(for: url))
        editor.controller.textView.insertText("[[Budget]] ")
        XCTAssertEqual(text("Open.md"), "Text")
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { editor.controller.source.contains("[[Money]]") }
        try await waitFor { self.text("Open.md") == editor.controller.source }
        other.split.closeCurrentDocument()
        try await waitFor { other.split.currentOpenDocumentURL == nil }
    }

    /// It is the file elsewhere that has the text.
    func testALinkToANoteElsewhereStaysOne() async throws {
        try write("", to: "Budget.md")
        try write("[b](Budget.md)", to: "Index.md")
        let elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: elsewhere) }
        try Data("[b](Budget.md)".utf8).write(to: elsewhere)
        let link = root.appendingPathComponent("Link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)
        browser.rename(item("Budget.md"), to: "Money")
        try await waitFor { self.text("Index.md") == "[b](Money.md)" }
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), elsewhere.path)
        XCTAssertEqual(try String(contentsOf: elsewhere, encoding: .utf8), "[b](Budget.md)")
    }

    /// On a device, the list of files has `/private` before their paths, and the system leaves that
    /// out only for places that exist. Nothing is at the old places any more.
    func testLinksFollowInAFolderThatHasTwoSpellings() async throws {
        let place = URL(fileURLWithPath: "/tmp/HiMarkdownTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: place) }
        for (name, text) in [
            "trip/Plan.md": "[b](../Budget.md)", "archive/Old.md": "", "Budget.md": "",
            "Index.md": "[p](trip/Plan.md) [n](Note.md)", "Note.md": "[p](trip/Plan.md) [b](Budget.md)"
        ] {
            let url = place.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(text.utf8).write(to: url)
        }
        try workspace.locations.add(place)
        let items = MyFilesStore().items(in: place, sort: .name, ascending: true)
        XCTAssertTrue(items.allSatisfy { $0.url.path.hasPrefix("/private/tmp/") })
        func item(_ name: String) throws -> MyFilesItem {
            try XCTUnwrap(items.first { $0.url.lastPathComponent == name })
        }
        func text(_ name: String) -> String? {
            try? String(contentsOf: place.appendingPathComponent(name), encoding: .utf8)
        }

        // The note moves while its link still waits for the new name of the folder.
        browser.rename(try item("trip"), to: "journey")
        browser.moveItems([try item("Note.md")], into: try item("archive").url)
        try await waitFor { text("archive/Note.md") == "[p](../journey/Plan.md) [b](../Budget.md)" }
        try await waitFor { text("Index.md") == "[p](journey/Plan.md) [n](archive/Note.md)" }
        XCTAssertEqual(text("journey/Plan.md"), "[b](../Budget.md)")
    }

    /// The alert itself, with what a person reads.
    func testTheQuestion() async throws {
        try write("", to: "Budget.md")
        try write("[[Budget]]", to: "Index.md")
        let notes = workspace.split.movedNotes
        notes.ask = { [weak notes] in await notes?.askInAlert(title: $0, message: $1) ?? .leave }
        // The first question goes away without an answer, and nothing waits for it any more.
        browser.rename(item("Budget.md"), to: "Costs")
        try await waitFor { front() != nil }
        front()?.dismiss(animated: false)
        try await waitFor { front() == nil }
        try write("[[Costs]]", to: "Index.md")
        browser.rename(item("Costs.md"), to: "Money")
        func front() -> UIAlertController? {
            var front: UIViewController? = workspace.split
            while let next = front?.presentedViewController { front = next }
            return front as? UIAlertController
        }
        try await waitFor { front() != nil }
        let alert = try XCTUnwrap(front())
        XCTAssertEqual(alert.title, String(format: L("Update the links to “%@”?"), "Money"))
        XCTAssertEqual(alert.message, L("1 document has links to update."))
        XCTAssertEqual(alert.actions.map(\.title), ["Update Links", "Always Update Links", "Don’t Update"].map(L))
        alert.dismiss(animated: false)
    }
}
