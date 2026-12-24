import UIKit
import XCTest
@testable import HiMarkdowniOS

/// The columns of the app in a window of their own, as narrow or as wide as a test needs.
@MainActor
final class TestWorkspace {
    let split: WorkspaceSplitViewController
    let window: UIWindow
    let locations: OutsideLocations
    private let parent = UIViewController()

    init(locations: OutsideLocations) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        self.locations = locations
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

/// Tests with a folder of notes in My Files, and a window that shows them.
@MainActor
class NotesTestCase: XCTestCase {
    private(set) var root: URL!
    private(set) var workspace: TestWorkspace!
    private var previous: String?

    override func setUp() async throws {
        previous = EditorPreferenceStore.lastOpenedDocument
        root = MyFilesStore.documentsRoot.appendingPathComponent("Linked notes \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
        workspace = try TestWorkspace(locations: OutsideLocations(defaults: defaults))
    }

    override func tearDown() async throws {
        workspace.split.closeCurrentDocument()
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
        workspace.window.isHidden = true
        workspace = nil
        EditorPreferenceStore.lastOpenedDocument = previous
        try? FileManager.default.removeItem(at: root)
    }

    /// Not for Objective-C, which every method of a test case is by default: there the closure would have to escape.
    @nonobjc final func waitFor(
        file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool
    ) async throws {
        for turn in 0..<500 where !condition() {
            if turn == 200 {
                Trace.log("HANG line \(line)")
                let mark = "/tmp/himarkdown-hang/\(UUID().uuidString)"
                FileManager.default.createFile(atPath: mark, contents: Data())
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "still not after five seconds", file: file, line: line)
    }

    func write(_ text: String, to name: String) throws {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    var files: [String] {
        (FileManager.default.subpaths(atPath: root.path) ?? []).sorted()
    }

    var openName: String? { workspace.split.currentOpenDocumentURL?.lastPathComponent }

    func open(_ name: String, _ text: String) async throws -> EditorViewController {
        try write(text, to: name)
        let url = root.appendingPathComponent(name)
        workspace.split.openDocument(url)
        // A note that is open closes first.
        try await waitFor {
            workspace.split.openEditor(for: url).map { $0.isDocumentReady && $0.view.window != nil } ?? false
        }
        return try XCTUnwrap(workspace.split.openEditor(for: url))
    }
}
