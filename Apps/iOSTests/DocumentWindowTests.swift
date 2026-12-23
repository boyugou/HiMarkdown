import UIKit
import XCTest
@testable import HiMarkdowniOS

/// A document can be given to a window of its own, and the outline finds room in a
/// narrow column.
@MainActor
final class DocumentWindowTests: XCTestCase {
    func testAWindowGetsTheDocumentItWasOpenedFor() async throws {
        let store = MyFilesStore()
        let own = try store.createDocument(named: "Window \(UUID().uuidString)", in: MyFilesStore.documentsRoot)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("window-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "window-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: own)
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        let locations = OutsideLocations(defaults: defaults)
        XCTAssertNil(
            SceneDelegate.activity(for: folder.appendingPathComponent("Note.md"), in: locations),
            "nothing to restore for a file outside every known place"
        )
        try locations.add(folder)
        let outside = try store.createDocument(named: "Note", in: folder)
        for url in [own, outside] {
            let activity = try XCTUnwrap(SceneDelegate.activity(for: url, in: locations))
            let reference = try XCTUnwrap(SceneDelegate.document(in: activity))
            let split = WorkspaceSplitViewController(locations: locations)
            XCTAssertTrue(split.openDocument(named: reference))
            for _ in 0..<200 where split.currentOpenDocumentURL == nil { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(split.currentOpenDocumentURL?.lastPathComponent, url.lastPathComponent)
            split.closeCurrentDocument()
        }
        XCTAssertNil(SceneDelegate.document(in: NSUserActivity(activityType: MarkdownHandoff.activityType)))
        let types = Bundle.main.object(forInfoDictionaryKey: "NSUserActivityTypes") as? [String]
        XCTAssertEqual(
            types?.contains(try XCTUnwrap(SceneDelegate.activity(for: own)).activityType), true,
            "a row dragged to the edge opens a window only for a declared type"
        )
    }

    func testANarrowIPadColumnShowsTheOutlineAsAPopover() async throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("An iPhone shows a sheet") }
        let saved = EditorPreferenceStore.outlineVisible
        EditorPreferenceStore.outlineVisible = false
        defer { EditorPreferenceStore.outlineVisible = saved }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Outline \(UUID().uuidString).md")
        let sections = (1...9).map { "## Section \($0)\n\nSome words about it.\n" }.joined(separator: "\n")
        try Data("# Guide\n\n\(sections)".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let editor = EditorViewController(document: MarkdownUIDocument(fileURL: url))
        let column = UINavigationController(rootViewController: editor)
        let root = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        window.isHidden = false
        defer { window.isHidden = true }
        root.addChild(column)
        column.view.frame = CGRect(x: root.view.bounds.width - 520, y: 0, width: 520, height: root.view.bounds.height)
        root.view.addSubview(column.view)
        column.didMove(toParent: root)
        for _ in 0..<200 where !editor.isDocumentReady { try await Task.sleep(for: .milliseconds(10)) }

        editor.toggleOutline()
        try await Task.sleep(for: .milliseconds(900))
        let shown = try XCTUnwrap(editor.presentedViewController as? UINavigationController)
        XCTAssertEqual(shown.modalPresentationStyle, .popover)
        XCTAssertLessThan(shown.view.bounds.width, 400)
        XCTAssertTrue(shown.viewControllers.first is DocumentOutlineViewController)
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let shot = XCTAttachment(image: image)
        shot.name = "outline-popover"
        shot.lifetime = .keepAlways
        add(shot)
        editor.dismiss(animated: false)
        await withCheckedContinuation { done in editor.flushAndCloseDocument { _ in done.resume() } }
    }
}
