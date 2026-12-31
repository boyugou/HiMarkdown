import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class SidebarListTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/notes")
    private let ids = (0..<3).map { _ in UUID() }
    private var controller: SidebarListController!
    private var window: NSWindow!
    private var log: [String] = []

    override func setUp() async throws {
        controller = SidebarListController()
        let scroll = controller.makeScrollView()
        // Never ordered in; it only lets the list have a size and the focus.
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 600), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        controller.actions.showDocument = { [unowned self] id in log.append("show \(ids.firstIndex(of: id)!)") }
        controller.actions.closeDocument = { [unowned self] id in log.append("close \(ids.firstIndex(of: id)!)") }
        controller.actions.openFiles = { [unowned self] urls, focusIf in
            log.append("open \(urls.map(\.lastPathComponent))")
            if focusIf != nil { log.append("focus on arrival") }
        }
        controller.actions.move = { [unowned self] in log.append("move \($0.map(\.path)) to \($1.path)") }
        controller.actions.moveToTrash = { [unowned self] in log.append("trash \($0.path)") }
        controller.actions.focusEditor = { [unowned self] in log.append("focus") }
    }

    override func tearDown() async throws {
        window.close()
        window = nil
        controller = nil
    }

    private func file(_ path: String) -> WorkspaceFileNode {
        let url = root.appendingPathComponent(path)
        return WorkspaceFileNode(url: url, name: url.lastPathComponent, isDirectory: false, children: nil)
    }

    private func content(active: Int? = 0, folderFiles: [String] = ["Plans/b.md", "Plans/c.md"]) -> SidebarContent {
        SidebarContent(
            documents: [("a.md", "a.md"), ("b.md", "Plans/b.md"), ("Untitled", nil)].enumerated().map {
                .init(
                    id: ids[$0], title: $1.0, detail: nil,
                    url: $1.1.map { root.appendingPathComponent($0) }, isEdited: false
                )
            },
            activeDocument: active.map { ids[$0] },
            folder: .init(url: root, name: "notes", nodes: [
                WorkspaceFileNode(
                    url: root.appendingPathComponent("Plans"), name: "Plans", isDirectory: true,
                    children: folderFiles.map(file)
                ),
                file("a.md")
            ])
        )
    }

    private var rows: [String] {
        (0..<controller.outline.numberOfRows).map { (controller.outline.item(atRow: $0) as? SidebarItem)?.title ?? "?" }
    }

    private var selection: String? {
        let row = controller.outline.selectedRow
        return row < 0 ? nil : "\(row) \(rows[row])"
    }

    private func press(_ characters: String, code: UInt16) {
        controller.outline.keyDown(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!)
    }

    private func pressDown() { press("\u{F701}", code: 125) }
    private func pressReturn() { press("\r", code: 36) }

    func testOpenDocumentsStandAboveTheFolderAndTheActiveOneIsSelected() {
        controller.show(content())
        XCTAssertEqual(rows, ["Open Files", "a.md", "b.md", "Untitled", "notes", "Plans", "a.md"])
        XCTAssertEqual(selection, "1 a.md")
        controller.show(content(active: 2))
        XCTAssertEqual(selection, "3 Untitled")
    }

    func testArrowKeysOnlyMoveTheSelectionAndReturnOpens() {
        controller.show(content())
        pressDown()
        pressDown()
        XCTAssertEqual(selection, "3 Untitled")
        pressDown()
        XCTAssertEqual(selection, "5 Plans", "titles of sections are skipped")
        XCTAssertEqual(log, [])

        pressReturn()
        XCTAssertEqual(rows.suffix(4), ["Plans", "b.md", "c.md", "a.md"], "Return discloses a folder")
        pressDown()
        pressReturn()
        XCTAssertEqual(log, ["open [\"b.md\"]", "focus on arrival"])
    }

    func testTypingANameSelectsIt() {
        controller.show(content())
        press("p", code: 35)
        XCTAssertEqual(selection, "5 Plans")
    }

    func testClickingTheNameOfAFolderDisclosesItAndASecondClickOfADoubleClickDoesNot() {
        controller.show(content())
        controller.click(row: 5)
        controller.click(row: 5, count: 2)
        XCTAssertTrue(rows.contains("c.md"))
        controller.click(row: 5)
        XCTAssertFalse(rows.contains("c.md"))
        XCTAssertEqual(log, [])
    }

    func testAnOpenFolderStaysOpenWhenItsFilesChange() {
        controller.show(content())
        controller.click(row: 5)
        controller.show(content(folderFiles: ["Plans/b.md", "Plans/c.md", "Plans/d.md"]))
        XCTAssertEqual(rows.suffix(5), ["Plans", "b.md", "c.md", "d.md", "a.md"])
    }

    func testTheSelectionStaysInTheSectionThatWasUsedLast() {
        controller.show(content())
        controller.click(row: 6)
        XCTAssertEqual(log, ["open [\"a.md\"]"])
        controller.show(content(active: 1))
        controller.show(content(active: 0))
        XCTAssertEqual(selection, "6 a.md")
        controller.click(row: 1)
        controller.show(content(active: 1))
        XCTAssertEqual(selection, "2 b.md")
    }

    func testAnEditedDocumentKeepsThePlaceOfSomeoneBrowsing() {
        controller.show(content())
        pressDown()
        var edited = content()
        edited.documents[0] = .init(id: ids[0], title: "a.md", detail: nil, url: nil, isEdited: true)
        controller.show(edited)
        XCTAssertEqual(selection, "2 b.md")
    }

    func testTheContextMenusOfferWhatFitsTheRow() {
        controller.show(content())
        func titles(_ row: Int) -> [String] {
            controller.menuItems(for: controller.outline.item(atRow: row) as! SidebarItem)
                .filter { !$0.isSeparatorItem }.map(\.title)
        }
        XCTAssertEqual(titles(1), ["Open in New Window", "Reveal in Finder", "Copy Path", "Close Tab"])
        XCTAssertEqual(titles(3), ["Open in New Window", "Close Tab"], "nothing on disk yet")
        XCTAssertEqual(titles(5).prefix(2), ["New Markdown File", "New Folder"])
        XCTAssertEqual(titles(6), [
            "Open", "Open in New Window", "Rename…", "Duplicate", "Reveal in Finder", "Copy Path", "Move to Trash"
        ])
        controller.menuItems(for: controller.outline.item(atRow: 2) as! SidebarItem).last.map {
            _ = $0.target?.perform($0.action)
        }
        XCTAssertEqual(log, ["close 1"])
    }

    @discardableResult
    private func pressCommandDelete(isRepeat: Bool = false) -> Bool {
        controller.outline.performKeyEquivalent(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{7F}",
            charactersIgnoringModifiers: "\u{7F}", isARepeat: isRepeat, keyCode: 51
        )!)
    }

    func testCommandDeleteMovesTheSelectedFileToTheTrash() {
        controller.show(content())
        window.makeFirstResponder(controller.outline)
        XCTAssertFalse(pressCommandDelete(), "a tab is selected")
        controller.outline.selectRowIndexes([6], byExtendingSelection: false)
        XCTAssertTrue(pressCommandDelete())
        XCTAssertTrue(pressCommandDelete(isRepeat: true))
        XCTAssertEqual(log, ["trash /notes/a.md"])
        window.makeFirstResponder(nil)
        XCTAssertFalse(pressCommandDelete(), "the text has the keyboard")
        XCTAssertEqual(log.count, 1)
    }

    /// The keys would move the next file to the Trash.
    func testNothingIsSelectedAfterTheSelectedFileIsGone() {
        controller.show(content())
        window.makeFirstResponder(controller.outline)
        controller.outline.expandItem(controller.outline.item(atRow: 5))
        controller.outline.selectRowIndexes([6], byExtendingSelection: false)
        XCTAssertEqual(selection, "6 b.md")
        controller.show(content(folderFiles: ["Plans/c.md"]))
        XCTAssertNil(selection)
        XCTAssertFalse(pressCommandDelete())
        pressDown()
        XCTAssertEqual(selection, "6 c.md", "the arrow keys go on from the same place")
        controller.show(content(folderFiles: ["Plans/d.md"]))
        press("\u{F700}", code: 126)
        XCTAssertEqual(selection, "5 Plans")
        XCTAssertEqual(log, [])

        // Without the keyboard, the list shows which document is active.
        controller.show(content(folderFiles: ["Plans/c.md"]))
        window.makeFirstResponder(nil)
        XCTAssertEqual(selection, "1 a.md")
    }

    /// Another document can become active without the person having chosen its file.
    func testOnlyTheTabOfAnotherActiveDocumentIsSelected() {
        controller.show(content())
        window.makeFirstResponder(controller.outline)
        controller.outline.selectRowIndexes([6], byExtendingSelection: false)
        controller.click(row: 6)
        controller.show(content(active: 1))
        XCTAssertEqual(selection, "2 b.md")
        controller.show(content(active: 0))
        XCTAssertEqual(selection, "1 a.md")
        XCTAssertFalse(pressCommandDelete())
    }

    func testNoFileOfAnotherFolderIsSelected() {
        controller.show(content())
        window.makeFirstResponder(controller.outline)
        controller.outline.selectRowIndexes([6], byExtendingSelection: false)
        var other = content()
        // It has a file of the same name.
        let url = URL(fileURLWithPath: "/other/a.md")
        other.folder = .init(url: URL(fileURLWithPath: "/other"), name: "other", nodes: [
            WorkspaceFileNode(url: url, name: "a.md", isDirectory: false, children: nil)
        ])
        controller.show(other)
        XCTAssertEqual(selection, "1 a.md")
        XCTAssertFalse(pressCommandDelete())
    }

    func testAFileMovesOnlyIntoAnotherFolder() {
        let plans = root.appendingPathComponent("Plans")
        XCTAssertTrue(SidebarListController.canMove([root.appendingPathComponent("a.md")], into: plans))
        XCTAssertFalse(SidebarListController.canMove([plans.appendingPathComponent("b.md")], into: plans))
        XCTAssertTrue(SidebarListController.canMove([plans.appendingPathComponent("b.md")], into: root))
        XCTAssertFalse(SidebarListController.canMove([plans], into: plans))
        XCTAssertFalse(SidebarListController.canMove([plans], into: plans.appendingPathComponent("Deeper")))
    }

    func testDocumentsOfTheSameNameShowTheirFolder() {
        func document(_ path: String) -> MarkdownDocument {
            let url = root.appendingPathComponent(path)
            return MarkdownDocument(
                displayName: url.lastPathComponent, text: "", fileURL: url, savedText: "",
                loadedFileModificationDate: nil
            )
        }
        var workspace = MarkdownDocumentWorkspace(initial: document("One/Plan.md"))
        workspace.addNew(document("Two/Plan.md"))
        workspace.addNew(document("Two/List.md"))
        let content = SidebarContent(workspace: workspace, folder: nil)
        XCTAssertEqual(content.documents.map(\.detail), ["One", "Two", nil])
    }

    func testWithoutAFolderTheListOffersToOpenOne() {
        controller.actions.openFolder = { [unowned self] in log.append("folder") }
        controller.show(SidebarContent())
        XCTAssertEqual(rows, ["Open Files", "Folder", "Open Folder…"])
        controller.click(row: 2)
        XCTAssertEqual(log, ["folder"])
    }
}
