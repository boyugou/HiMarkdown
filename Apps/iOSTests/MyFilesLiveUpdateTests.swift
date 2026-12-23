import UIKit
import XCTest
@testable import HiMarkdowniOS

/// The file list follows its folder while it is on screen, so a document saved
/// there by another app appears without a manual refresh.
@MainActor
final class MyFilesLiveUpdateTests: XCTestCase {
    func testAFileSavedByAnotherAppAppearsInTheOpenList() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("One".utf8).write(to: root.appendingPathComponent("One.md"))

        let browser = MyFilesViewController(directory: root, isRoot: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        window.rootViewController = UINavigationController(rootViewController: browser)
        window.isHidden = false
        window.layoutIfNeeded()
        defer { window.isHidden = true }
        try await waitForRows(1, in: browser)

        try Data("Two".utf8).write(to: root.appendingPathComponent("Two.md"))
        try await waitForRows(2, in: browser)

        try FileManager.default.removeItem(at: root.appendingPathComponent("One.md"))
        try await waitForRows(1, in: browser)
    }

    private func waitForRows(_ count: Int, in browser: MyFilesViewController) async throws {
        let list = try XCTUnwrap(browser.view.subviews.compactMap { $0 as? UICollectionView }.first)
        for _ in 0..<100 where list.numberOfItems(inSection: 0) != count {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(list.numberOfItems(inSection: 0), count)
    }
}
