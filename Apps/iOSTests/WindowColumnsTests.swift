import UIKit
import XCTest
@testable import HiMarkdowniOS

/// A window goes from one column to two when a large iPhone is turned on its side,
/// or when an iPad window is made wider.
@MainActor
final class WindowColumnsTests: XCTestCase {
    @MainActor
    private final class Workspace {
        let split: WorkspaceSplitViewController
        let parent = UIViewController()
        let window: UIWindow

        init(locations: OutsideLocations) throws {
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            split = WorkspaceSplitViewController(locations: locations)
            parent.traitOverrides.horizontalSizeClass = .compact
            window.rootViewController = parent
            parent.addChild(split)
            split.view.frame = parent.view.bounds
            split.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            parent.view.addSubview(split.view)
            split.didMove(toParent: parent)
            window.isHidden = false
            window.layoutIfNeeded()
        }

        var isWide: Bool {
            get { !split.isCollapsed }
            set {
                parent.traitOverrides.horizontalSizeClass = newValue ? .regular : .compact
                window.layoutIfNeeded()
            }
        }
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }

    private func open(_ text: String) async throws -> (Workspace, EditorViewController, URL) {
        let previous = EditorPreferenceStore.lastOpenedDocument
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Columns \(UUID().uuidString).md")
        try Data(text.utf8).write(to: url)
        let suite = "columns-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let workspace = try Workspace(locations: OutsideLocations(defaults: defaults))
        addTeardownBlock { @MainActor in
            workspace.window.isHidden = true
            EditorPreferenceStore.lastOpenedDocument = previous
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: url)
        }
        try await waitFor { workspace.split.isCollapsed }
        workspace.split.openDocument(url)
        let editor = try XCTUnwrap(workspace.split.openEditor(for: url))
        try await waitFor { editor.isDocumentReady && editor.view.window != nil }
        return (workspace, editor, url)
    }

    func testTheOpenDocumentStaysOpenWhenTheWindowGetsWideAndNarrowAgain() async throws {
        let (workspace, editor, url) = try await open("Day one")
        for isWide in [true, false, true] {
            workspace.isWide = isWide
            try await waitFor { workspace.isWide == isWide && editor.view.window != nil }
            // Closing takes a few turns of the run loop.
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertIdentical(workspace.split.openEditor(for: url), editor, "wide: \(isWide)")
            XCTAssertTrue(editor.isDocumentReady, "wide: \(isWide)")
        }
        let appended = try await editor.appendToLiveDocument("Day two")
        XCTAssertTrue(appended)
        workspace.split.closeCurrentDocument()
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Day one\nDay two")
    }

    func testWritingGoesOnWhenTheColumnsChange() async throws {
        let (workspace, editor, _) = try await open("Day one\n\n| Item | Count |\n| --- | --- |\n| Alpha | 1 |")
        let controller = editor.controller, view = controller.textView
        view.selectedRange = NSRange(location: 3, length: 0)
        XCTAssertTrue(view.becomeFirstResponder())
        for isWide in [true, false] {
            workspace.isWide = isWide
            try await waitFor { workspace.isWide == isWide && view.window != nil && view.isFirstResponder }
            XCTAssertEqual(view.selectedRange, NSRange(location: 3, length: 0), "wide: \(isWide)")
        }

        let table = (controller.source as NSString).range(of: "| Item").location
        controller.reopenCellEditor(carrierLocation: table, displayRow: 1, displayColumn: 0)
        controller.activeCellField?.insertText("X")
        controller.activeCellField?.selectedRange = NSRange(location: 2, length: 0)
        for isWide in [true, false] {
            workspace.isWide = isWide
            try await waitFor { workspace.isWide == isWide && controller.activeCellField?.isFirstResponder == true }
            XCTAssertEqual(controller.activeCellField?.text, "AlphaX", "wide: \(isWide)")
            XCTAssertEqual(controller.activeCellField?.selectedRange, NSRange(location: 2, length: 0))
        }

        controller.commitPendingInput()
        view.resignFirstResponder()
        workspace.isWide = true
        try await waitFor { workspace.isWide && view.window != nil }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(controller.editingPlace, "nobody was writing")
        workspace.split.closeCurrentDocument()
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
    }

    func testGoingBackToTheListClosesTheDocument() async throws {
        let (workspace, _, _) = try await open("Day one")
        let list = try XCTUnwrap(workspace.split.rootBrowser.navigationController)
        list.popToRootViewController(animated: false)
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
        workspace.isWide = true
        try await waitFor { workspace.isWide }
        XCTAssertNil(workspace.split.currentOpenDocumentURL)
    }
}
