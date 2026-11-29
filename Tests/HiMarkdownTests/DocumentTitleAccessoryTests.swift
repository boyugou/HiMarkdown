import AppKit
import XCTest
@testable import HiMarkdown

/// State-level coverage of the click-to-rename title control that lives in the
/// toolbar's principal slot. The label's exact pixel match to the system title
/// bar can only be judged visually and is verified at launch; these tests pin
/// the interaction contract: the label↔field morph, the seeded field, the
/// commit/cancel routing, and the disabled state for an untitled document.
@MainActor
final class DocumentTitleRenameViewTests: XCTestCase {
    private func makeWindow() -> NSWindow {
        NSWindow(
            contentRect: .init(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
    }

    private func installedControl(
        title: String,
        renameEnabled: Bool
    ) -> (DocumentTitleRenameView, NSWindow) {
        let window = makeWindow()
        let control = DocumentTitleRenameView()
        window.contentView?.addSubview(control)
        control.documentTitle = title
        control.isRenameEnabled = renameEnabled
        return (control, window)
    }

    func testShowsTitleAsLabelWhenNotRenaming() {
        let (control, _) = installedControl(title: "Notes.md", renameEnabled: true)
        XCTAssertEqual(control.displayedLabelText, "Notes.md")
        XCTAssertFalse(control.isRenaming)
        XCTAssertFalse(control.isPresentingEditField)
    }

    func testStartRenameRevealsFieldSeededWithCurrentTitle() {
        let (control, _) = installedControl(title: "Report.md", renameEnabled: true)
        control.startRename()
        XCTAssertTrue(control.isRenaming)
        XCTAssertTrue(control.isPresentingEditField, "the editable field replaces the label")
        XCTAssertEqual(control.editingFieldText, "Report.md", "the field is seeded with the current title")
    }

    func testCommittingADifferentNamePostsRenameWithThatName() {
        let (control, window) = installedControl(title: "Report.md", renameEnabled: true)
        control.startRename()
        control.editingFieldText = "Quarterly"

        var postedName: String?
        var postedWindow: NSWindow?
        let token = NotificationCenter.default.addObserver(
            forName: .renameHiMarkdownDocument, object: nil, queue: nil
        ) { note in
            postedName = note.object as? String
            postedWindow = note.userInfo?[RenameNotificationKey.window] as? NSWindow
        }
        defer { NotificationCenter.default.removeObserver(token) }

        control.commitRename()

        XCTAssertEqual(postedName, "Quarterly", "commit routes the entered name to the rename path")
        XCTAssertTrue(postedWindow === window, "the post carries the control's own window for routing")
        XCTAssertFalse(control.isRenaming, "committing returns to the label")
        XCTAssertFalse(control.isPresentingEditField)
    }

    func testCommittingAnUnchangedNameDoesNotPostRename() {
        let (control, _) = installedControl(title: "Same.md", renameEnabled: true)
        control.startRename()
        // Leave the field at the seeded title.

        var posted = false
        let token = NotificationCenter.default.addObserver(
            forName: .renameHiMarkdownDocument, object: nil, queue: nil
        ) { _ in posted = true }
        defer { NotificationCenter.default.removeObserver(token) }

        control.commitRename()

        XCTAssertFalse(posted, "an unchanged name is a no-op, not a rename")
        XCTAssertFalse(control.isRenaming)
    }

    func testCommittingAnEmptyNameDoesNotPostRename() {
        let (control, _) = installedControl(title: "Draft.md", renameEnabled: true)
        control.startRename()
        control.editingFieldText = "   "

        var posted = false
        let token = NotificationCenter.default.addObserver(
            forName: .renameHiMarkdownDocument, object: nil, queue: nil
        ) { _ in posted = true }
        defer { NotificationCenter.default.removeObserver(token) }

        control.commitRename()

        XCTAssertFalse(posted, "an empty name never renames")
        XCTAssertFalse(control.isRenaming)
    }

    func testCancelRenameDiscardsWithoutPosting() {
        let (control, _) = installedControl(title: "Keep.md", renameEnabled: true)
        control.startRename()
        control.editingFieldText = "Discarded"

        var posted = false
        let token = NotificationCenter.default.addObserver(
            forName: .renameHiMarkdownDocument, object: nil, queue: nil
        ) { _ in posted = true }
        defer { NotificationCenter.default.removeObserver(token) }

        control.cancelRename()

        XCTAssertFalse(posted, "cancel never renames")
        XCTAssertFalse(control.isRenaming)
        XCTAssertEqual(control.displayedLabelText, "Keep.md", "cancel restores the original title")
    }

    func testRenameGestureDisabledForUntitledDocument() {
        let (control, _) = installedControl(title: "Untitled.md", renameEnabled: false)
        // startRename is the same entry point the click uses; with rename
        // disabled it must not enter editing, so an untitled draft has no rename
        // affordance.
        control.startRename()
        XCTAssertFalse(control.isRenameEnabled)
        XCTAssertFalse(control.isRenaming, "rename is a no-op with no file on disk to rename")
        XCTAssertFalse(control.isPresentingEditField)
    }

    func testDisablingRenameWhileRenamingCancelsTheEdit() {
        let (control, _) = installedControl(title: "Note.md", renameEnabled: true)
        control.startRename()
        XCTAssertTrue(control.isRenaming)

        control.isRenameEnabled = false

        XCTAssertFalse(control.isRenaming, "losing the represented URL mid-edit cancels the rename")
        XCTAssertFalse(control.isPresentingEditField)
    }

    func testTitleUpdateWhileNotRenamingUpdatesTheLabel() {
        let (control, _) = installedControl(title: "First.md", renameEnabled: true)
        control.documentTitle = "Second.md"
        XCTAssertEqual(control.displayedLabelText, "Second.md")
    }

    func testTitleUpdateWhileRenamingDoesNotClobberTheField() {
        let (control, _) = installedControl(title: "First.md", renameEnabled: true)
        control.startRename()
        control.editingFieldText = "user typing"
        // A background state refresh should not overwrite what the user is typing.
        control.documentTitle = "Second.md"
        XCTAssertEqual(control.editingFieldText, "user typing")
    }

    func testEmptyTitleCannotStartRename() {
        let (control, _) = installedControl(title: "", renameEnabled: true)
        control.startRename()
        XCTAssertFalse(control.isRenaming, "an empty title has nothing to rename")
    }
}
