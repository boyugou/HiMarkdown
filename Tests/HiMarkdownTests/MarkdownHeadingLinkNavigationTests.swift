import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownHeadingLinkNavigationTests: XCTestCase {
    func testEncodedChineseAnchorNavigatesWithinTheMacEditor() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let padding = Array(repeating: "Field notes from the first visit.\n\n", count: 28).joined()
        let source = "[海边](#%E6%B5%B7%E8%BE%B9%E8%A7%82%E5%AF%9F)\n\n" + padding + "## 海边观察\n\n潮水。"
        let ns = source as NSString
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()

        XCTAssertTrue(container.openLink(at: ns.range(of: "海边").location))
        let heading = ns.range(of: "## 海边观察")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: heading.location, length: 0))
        let glyph = try XCTUnwrap(container.textView.glyphRect(forCharacterRange: NSRange(
            location: heading.location + 3,
            length: 1
        )))
        XCTAssertTrue(container.textView.visibleRect.intersects(glyph))
    }

    func testRelativeLinkOpensTheMarkdownFileInTheEditorAndRevealsItsHeading() throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = folder.appendingPathComponent("Index.md")
        let detail = folder.appendingPathComponent("Detail #1.md")
        let source = "[Details](./Detail%20%231.md#%E6%B5%B7%E8%BE%B9%E8%A7%82%E5%AF%9F)"
        let padding = Array(repeating: "Field notes from the first visit.\n\n", count: 28).joined()
        try (padding + "## 海边观察\n\n潮水。").write(to: detail, atomically: true, encoding: .utf8)
        var externalURLs: [URL] = []
        let host = makeMarkdownTextViewFocusedEditor { externalURLs.append($0) }
        let container = host.container
        let target = makeMarkdownTextViewFocusedEditor()
        let session = UUID()
        let targetText = try MarkdownFileService().load(detail).text
        // This is the text in the open target tab, before any unsaved
        // changes have been written to the destination file.
        let liveText = "Notes from a second visit.\n\n" + targetText
        target.container.installDocumentSession(session)
        target.container.updateText(liveText)
        target.container.layoutSubtreeIfNeeded()
        target.container.finalizeDeferredWidthTracking()
        target.container.ensureFullDocumentLayout()
        container.documentURL = index
        container.updateText(source)

        var destination: URL?
        container.openLocalDocumentLink = { url, fragment in
            destination = url
            if let fragment {
                target.container.scheduleWorkspaceReveal(WorkspaceRevealRequest(
                    sessionID: session,
                    destination: .heading(fragment)
                ))
            }
            return true
        }

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "Details").location))
        XCTAssertEqual(destination, detail.standardizedFileURL)
        XCTAssertTrue(externalURLs.isEmpty)
        XCTAssertTrue(target.container.resolveWorkspaceReveal())
        let heading = (liveText as NSString).range(of: "## 海边观察")
        XCTAssertEqual(target.container.textView.selectedRange(), NSRange(location: heading.location, length: 0))
        let glyph = try XCTUnwrap(target.container.textView.glyphRect(
            forCharacterRange: NSRange(location: heading.location + 3, length: 1)
        ))
        XCTAssertTrue(target.container.textView.visibleRect.intersects(glyph))
        XCTAssertFalse(target.container.resolveWorkspaceReveal(), "A second layout must not scroll again")
    }

    func testOnlyTheLatestDestinationIsRevealedAndAFormerTabCannotScrollTheNewTab() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let original = UUID()
        container.installDocumentSession(original)
        let source = "# First\n\nDetails\n\n# Second\n\nMore details."
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()

        container.scheduleWorkspaceReveal(WorkspaceRevealRequest(sessionID: original, destination: .heading("#first")))
        container.scheduleWorkspaceReveal(WorkspaceRevealRequest(sessionID: original, destination: .heading("#second")))
        XCTAssertTrue(container.resolveWorkspaceReveal())
        let second = (source as NSString).range(of: "# Second").location
        XCTAssertEqual(container.textView.selectedRange().location, second)

        container.scheduleWorkspaceReveal(WorkspaceRevealRequest(sessionID: original, destination: .heading("#second")))
        container.installDocumentSession(UUID())
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertFalse(container.resolveWorkspaceReveal())
        XCTAssertEqual(container.textView.selectedRange().location, 0)
    }

    func testSameDocumentFileLinkWithHeadingDoesNotReopenTheDocument() {
        var externalURLs: [URL] = []
        let host = makeMarkdownTextViewFocusedEditor { externalURLs.append($0) }
        let container = host.container
        let source = "[Details](./Index.md#details)\n\n## Details\n\nNotes."
        container.documentURL = URL(fileURLWithPath: "/workspace/Index.md")
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.openLocalDocumentLink = { _, _ in
            XCTFail("A link to the current document must keep the current editor session")
            return true
        }
        XCTAssertTrue(container.openLink(at: 2))
        XCTAssertEqual(
            container.textView.selectedRange().location,
            (source as NSString).range(of: "## Details").location
        )
        XCTAssertTrue(externalURLs.isEmpty)
    }

    func testNewerDirectNavigationSupersedesThePendingReveal() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let session = UUID()
        let source = "[Skip](#second)\n\n# First\n\nFirst notes.\n\n# Second\n\nMore notes."
        container.installDocumentSession(session)
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let stale = WorkspaceRevealRequest(sessionID: session, destination: .heading("#first"))
        container.scheduleWorkspaceReveal(stale)

        XCTAssertTrue(container.openLink(at: 2))
        XCTAssertEqual(container.textView.selectedRange().location, (source as NSString).range(of: "# Second").location)
        XCTAssertFalse(stale.isPending(for: session))
        XCTAssertFalse(container.resolveWorkspaceReveal())
    }

    func testRevealWaitsForTheDestinationToRender() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let session = UUID()
        let source = String(repeating: "Field notes.\n\n", count: 24) + "## Map\n\nDetails"
        container.installDocumentSession(session)
        container.updateTextAwaitingFirstLayout(source)
        let request = WorkspaceRevealRequest(sessionID: session, destination: .heading("#map"))
        container.scheduleWorkspaceReveal(request)

        XCTAssertFalse(container.resolveWorkspaceReveal())
        XCTAssertTrue(request.isPending(for: session))
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        XCTAssertTrue(container.resolveWorkspaceReveal())
        XCTAssertEqual(container.textView.selectedRange().location, (source as NSString).range(of: "## Map").location)
        container.scheduleWorkspaceReveal(request)
        XCTAssertNil(container.pendingWorkspaceReveal)
    }

    func testImmediateTypingAfterFollowingALinkGoesIntoTheHeadingTitle() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let session = UUID()
        var source = "Read this first.\n\n# Map\n\nField notes."
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        container.textView.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.installDocumentSession(session)
        container.updateTextAwaitingFirstLayout(source)
        let reveal = WorkspaceRevealRequest(sessionID: session, destination: .heading("#map"))
        container.scheduleWorkspaceReveal(reveal)
        XCTAssertFalse(container.resolveWorkspaceReveal())
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
            characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7
        ))

        container.textView.keyDown(with: event)

        XCTAssertEqual(source, "Read this first.\n\n# xMap\n\nField notes.")
        XCTAssertFalse(reveal.isPending(for: session))
    }
}
