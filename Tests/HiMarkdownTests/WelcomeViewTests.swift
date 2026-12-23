import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class WelcomeViewTests: XCTestCase {
    /// SwiftUI describes its views only while an assistive app is in use.
    private func describeViews(_ isOn: Bool) {
        NSApplication.shared.accessibilitySetValue(
            isOn, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        )
    }

    /// Every button that VoiceOver finds below `element`.
    private func buttons(in element: AnyObject) -> [AnyObject] {
        let children = (element.accessibilityChildren?() ?? []).flatMap { buttons(in: $0 as AnyObject) }
        return element.accessibilityRole?() == .button ? [element] + children : children
    }

    func testOffersEveryStartAndTheRecentItems() async throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let folder = directory.appendingPathComponent("Field notes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Harbor walk.md")
        try Data("Text".utf8).write(to: file)
        overridePreference(RecentDocumentsStore.storageKey, with: [file.path])
        overridePreference(RecentFoldersStore.recentsKey, with: [folder.path])
        overridePreference(RecentFoldersStore.pinnedKey, with: [String]())
        NotificationCenter.default.post(
            name: RecentDocumentsStore.didChangeNotification, object: RecentDocumentsStore.shared
        )

        var chosen: [String] = []
        let view = WelcomeView(
            newDocument: { chosen.append("new") }, openDocument: { chosen.append("open") },
            openFolder: { chosen.append("folder") },
            openRecentDocument: { chosen.append($0.lastPathComponent) },
            openRecentFolder: { chosen.append($0.lastPathComponent) }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled],
            backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }

        describeViews(true)
        defer { describeViews(false) }
        for _ in 0..<200 where buttons(in: host).count < 5 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        for button in buttons(in: host) { XCTAssertEqual(button.accessibilityPerformPress?(), true) }
        XCTAssertEqual(chosen, ["new", "open", "folder", "Harbor walk.md", "Field notes"])
    }
}
