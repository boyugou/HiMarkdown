import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class ThemeSampleTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.contentView = nil
        window = nil
    }

    private func sample(of view: some View, dark: Bool = false) throws -> MarkdownTextViewContainer {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 560), styleMask: [.titled],
            backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view)
        self.window = window
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        return try XCTUnwrap(find(in: window.contentView))
    }

    private func find(in view: NSView?) -> MarkdownTextViewContainer? {
        if let found = view as? MarkdownTextViewContainer { return found }
        return view?.subviews.lazy.compactMap { self.find(in: $0) }.first
    }

    func testShowsTheTextColorsOfTheTheme() throws {
        let tokens: [ThemeColorToken] = [
            .text, .heading, .secondaryText, .link, .codeText,
            .syntaxKeyword, .syntaxString, .syntaxNumber, .syntaxComment, .syntaxType,
        ]
        var theme = EditorTheme(name: "Every color")
        for (index, token) in tokens.enumerated() {
            theme.setHex(String(format: "#%02X1020", 20 + index * 10), for: token)
        }
        let page = try sample(of: ThemeSample(theme: theme).frame(width: 460, height: 400))

        var shown = Set<String>()
        let storage = try XCTUnwrap(page.textView.textStorage)
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, _, _ in
            for case let color as NSColor in attributes.values { shown.insert(ThemeColor.hex(from: color)) }
        }
        for token in tokens {
            XCTAssertTrue(shown.contains(try XCTUnwrap(theme.hex(for: token))), "\(token) is not in the sample")
        }
    }

    func testAThemeKeepsItsOwnAppearanceInAWindowOfTheOther() throws {
        let page = try sample(of: ThemeSample(theme: .midnight).frame(width: 460, height: 400))
        XCTAssertEqual(page.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .darkAqua)
        let follower = try sample(of: ThemeSample(theme: .system).frame(width: 460, height: 400), dark: true)
        XCTAssertEqual(follower.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .darkAqua)
    }

    func testTheSettingsShowTheSelectedThemeAndItIsNoEditor() throws {
        overridePreference(ThemeStore.selectedIDKey, with: EditorTheme.midnight.id.uuidString)
        let page = try sample(of: ThemeSettingsView())
        XCTAssertEqual(page.renderSettings.palette.theme, .midnight)
        XCTAssertEqual(page.textView.string, ThemeSample.text)
        XCTAssertFalse(page.textView.isEditable)

        // Commands go to the front window, which can be Settings.
        XCTAssertFalse(page.isCommandTargetWindow)
    }
}
