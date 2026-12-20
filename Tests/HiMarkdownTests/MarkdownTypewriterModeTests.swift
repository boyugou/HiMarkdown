import AppKit
import MarkdownRender
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTypewriterModeTests: XCTestCase {
    func testTypewriterModeCentersTheCurrentLineInLongProse() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = (1...45).map { "Reading line \($0)." }.joined(separator: "\n\n")
        host.container.updateText(source)
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        host.container.ensureFullDocumentLayout()
        let location = (source as NSString).range(of: "Reading line 23").location + 4
        view.setSelectedRange(NSRange(location: location, length: 0))
        host.container.typewriterMode = true
        XCTAssertEqual(
            host.container.scrollView.contentView.bounds.midY,
            try lineRect(in: view, at: location).midY,
            accuracy: 1
        )
    }

    func testTypewriterModeDoesNotResetHorizontalPan() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = (1...45).map { "Reading line \($0) with text to pan across." }.joined(separator: "\n\n")
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        container.scrollView.allowsMagnification = true
        let location = (source as NSString).range(of: "Reading line 23").location + 4
        view.setSelectedRange(NSRange(location: location, length: 0))
        host.container.typewriterMode = true
        container.scrollView.setMagnification(2.0, centeredAt: .zero)
        container.layoutSubtreeIfNeeded()
        let clip = container.scrollView.contentView
        let target = NSRect(origin: NSPoint(x: 72, y: clip.bounds.minY), size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        let horizontalOrigin = clip.bounds.minX
        XCTAssertGreaterThan(horizontalOrigin, 0)
        container.recenterCursorIfNeeded()
        XCTAssertEqual(clip.bounds.minX, horizontalOrigin, accuracy: 0.25)
        XCTAssertEqual(clip.bounds.midY, try lineRect(in: view, at: location).midY, accuracy: 1)
    }

    func testTypewriterModeKeepsTheLastEmptyLineAtTheWritingPosition() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = (1...40).map { "Reading line \($0)." }.joined(separator: "\n\n") + "\n"
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))

        container.typewriterMode = true

        let manager = try XCTUnwrap(view.layoutManager)
        let textContainer = try XCTUnwrap(view.textContainer)
        XCTAssertTrue(manager.extraLineFragmentTextContainer === textContainer)
        let lastLine = manager.extraLineFragmentRect.offsetBy(
            dx: view.textContainerOrigin.x,
            dy: view.textContainerOrigin.y
        )
        let clip = container.scrollView.contentView
        XCTAssertEqual(clip.bounds.midY, lastLine.midY, accuracy: 1)
        XCTAssertEqual(clip.constrainBoundsRect(clip.bounds).minY, clip.bounds.minY, accuracy: 1)
        XCTAssertEqual(view.string, source)
    }

    func testTypewriterModeTracksBothVisualSidesOfASoftWrap() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let prefix = Array(repeating: "Earlier paragraph.", count: 20).joined(separator: "\n\n") + "\n\n"
        let source = prefix + String(repeating: "Wrapped prose with a few words. ", count: 12) + "\n\n" + prefix
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let manager = try XCTUnwrap(view.layoutManager)
        let firstGlyph = manager.glyphIndexForCharacter(at: prefix.utf16.count)
        var fragment = NSRange()
        _ = manager.lineFragmentRect(forGlyphAt: firstGlyph, effectiveRange: &fragment)
        let boundary = manager.characterIndexForGlyph(at: NSMaxRange(fragment))
        let first = try lineRect(in: view, at: boundary - 1)
        let second = try lineRect(in: view, at: boundary)
        XCTAssertLessThan(first.midY, second.midY)
        container.typewriterMode = true
        for (affinity, line) in [(NSSelectionAffinity.upstream, first), (.downstream, second)] {
            view.setSelectedRange(NSRange(location: boundary, length: 0), affinity: affinity, stillSelecting: false)
            container.recenterCursorIfNeeded()
            XCTAssertEqual(container.scrollView.contentView.bounds.midY, line.midY, accuracy: 1)
        }
    }

    func testReturnAndTypingStayAtTheWritingPositionAtEOF() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        var source = Array(repeating: "A reading line before the end.", count: 40).joined(separator: "\n\n")
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.sourceCodeMode = true
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        container.typewriterMode = true
        let clip = container.scrollView.contentView
        let manager = try XCTUnwrap(view.layoutManager)
        let firstLineY = try lineRect(in: view, at: source.utf16.count - 1).midY
        XCTAssertEqual(firstLineY - clip.bounds.midY, 0, accuracy: 1)

        view.insertNewline(nil)
        await finishNativeInput()
        XCTAssertTrue(source.hasSuffix("\n"))
        XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))
        manager.ensureLayout(forCharacterRange: NSRange(location: source.utf16.count - 1, length: 1))
        XCTAssertTrue(manager.extraLineFragmentTextContainer === view.textContainer)
        let extra = manager.extraLineFragmentRect.offsetBy(
            dx: view.textContainerOrigin.x,
            dy: view.textContainerOrigin.y
        )
        XCTAssertEqual(extra.midY - clip.bounds.midY, 0, accuracy: 1)
        view.insertText("h", replacementRange: view.selectedRange())
        await finishNativeInput()
        XCTAssertEqual(try lineRect(in: view, at: source.utf16.count - 1).midY - clip.bounds.midY, 0, accuracy: 1)
        XCTAssertTrue(source.hasSuffix("\nh"))
        XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))

        view.insertText("i", replacementRange: view.selectedRange())
        XCTAssertNotNil(container.pendingTypewriterRecenter)
        NotificationCenter.default.post(
            name: NSScrollView.willStartLiveScrollNotification,
            object: container.scrollView
        )
        XCTAssertNil(container.pendingTypewriterRecenter)
        let readingLine = try lineRect(in: view, at: 0)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: readingLine.midY))
        container.scrollView.reflectScrolledClipView(clip)
        let readingOrigin = clip.bounds.origin
        let readingOffset = readingLine.minY - readingOrigin.y

        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(clip.bounds.minY, readingOrigin.y, accuracy: 1)
        await finishNativeInput()
        XCTAssertEqual(
            try lineRect(in: view, at: 0).minY - clip.bounds.minY,
            readingOffset,
            accuracy: 1,
            "Deferred native layout must retain the reading position"
        )
        XCTAssertTrue(source.hasSuffix("\nhi"))
    }

    func testReadingResizeClampsAndRecoversWithoutOverridingAnExplicitScroll() {
        let clip = MarkdownWritingClipView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 600))
        clip.documentView = document
        clip.centersEditingLine = true
        clip.scroll(to: NSPoint(x: 0, y: 160))
        XCTAssertEqual(clip.bounds.minY, 160, accuracy: 0.5)

        clip.resizeDocumentPreservingReadingOrigin(textVersion: 1) {
            document.setFrameSize(NSSize(width: 320, height: 220))
            clip.resizeDocumentPreservingReadingOrigin(textVersion: 1) {
                let proposal = NSRect(origin: .zero, size: clip.bounds.size)
                let constrained = clip.constrainBoundsRect(proposal)
                XCTAssertEqual(constrained.minY, 120, accuracy: 0.5)
                clip.scroll(to: constrained.origin)
            }
        }

        XCTAssertEqual(clip.bounds.minY, 120, accuracy: 0.5)
        clip.resizeDocumentPreservingReadingOrigin(textVersion: 1) {
            document.setFrameSize(NSSize(width: 320, height: 600))
        }
        XCTAssertEqual(clip.bounds.minY, 160, accuracy: 0.5)

        clip.resizeDocumentPreservingReadingOrigin(textVersion: 1) {
            document.setFrameSize(NSSize(width: 320, height: 220))
        }
        let proposedUserScroll = NSRect(x: 0, y: 10, width: 320, height: 200)
        clip.scroll(to: clip.constrainBoundsRect(proposedUserScroll).origin)
        clip.resizeDocumentPreservingReadingOrigin(textVersion: 1) {
            document.setFrameSize(NSSize(width: 320, height: 600))
        }
        XCTAssertEqual(clip.bounds.minY, 10, accuracy: 0.5)

        clip.scroll(to: NSPoint(x: 0, y: 160))
        clip.resizeDocumentPreservingReadingOrigin(textVersion: 1) {
            document.setFrameSize(NSSize(width: 320, height: 220))
        }
        clip.resizeDocumentPreservingReadingOrigin(textVersion: 2) {
            document.setFrameSize(NSSize(width: 320, height: 600))
        }
        XCTAssertEqual(clip.bounds.minY, 120, accuracy: 0.5)
    }

    func testFirstLineCentersAndDisablingModeClampsTheExtraScrollSpace() throws {
        for theme: EditorTheme in [.daylight, .midnight] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            container.renderSettings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            container.wantsLayer = true
            container.layer?.backgroundColor = view.editorCanvasBackgroundColor.cgColor
            let source = "Writing starts here.\n\nThe first paragraph can sit in the center."
            container.updateText(source)
            container.layoutSubtreeIfNeeded()
            container.finalizeDeferredWidthTracking()
            container.ensureFullDocumentLayout()
            view.setSelectedRange(NSRange(location: 7, length: 0))
            let selection = view.selectedRange()
            let clip = container.scrollView.contentView

            container.typewriterMode = true

            XCTAssertLessThan(clip.bounds.minY, 0)
            XCTAssertEqual(clip.bounds.midY, try lineRect(in: view, at: selection.location).midY, accuracy: 1)
            XCTAssertEqual(clip.constrainBoundsRect(clip.bounds).minY, clip.bounds.minY, accuracy: 1)
            try captureAffordance(
                container,
                rect: container.bounds,
                name: "typewriter-first-line-\(theme.name.lowercased())"
            )

            container.typewriterMode = false

            XCTAssertEqual(clip.bounds.minY, 0, accuracy: 1)
            XCTAssertEqual(view.selectedRange(), selection)
            XCTAssertEqual(view.string, source)
        }
    }

    func testFirstCharacterInBlankSourceModeKeepsTheWritingPosition() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.sourceCodeMode = true
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.typewriterMode = true
        let clip = container.scrollView.contentView
        let emptyY = clip.bounds.minY

        view.insertText("h", replacementRange: view.selectedRange())
        await finishNativeInput()

        XCTAssertEqual(source, "h")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertEqual(clip.bounds.minY, emptyY, accuracy: 2)
        XCTAssertEqual(clip.bounds.midY, try lineRect(in: view, at: 0).midY, accuracy: 1)
    }

    func testSavedModeCentersWhenTheEditorGetsItsFirstRealViewport() async throws {
        let container = MarkdownTextViewContainer(frame: .zero)
        container.typewriterMode = true
        container.updateTextAwaitingFirstLayout("Start here.\n\nThe editor has just opened.")
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = container
        window.makeFirstResponder(container.textView)
        container.layoutSubtreeIfNeeded()
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }

        let view = container.textView
        let clip = container.scrollView.contentView
        XCTAssertTrue(window.firstResponder === view)
        XCTAssertLessThan(clip.bounds.minY, 0)
        XCTAssertEqual(clip.bounds.midY, try lineRect(in: view, at: 0).midY, accuracy: 1)
    }

    func testAStyledReflowKeepsCenteredTypingButDoesNotPullBackAfterScrollingAway() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = (1...60).map { "Writing position \($0)." }.joined(separator: "\n\n")
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let location = (source as NSString).range(of: "Writing position 30").location + 4
        view.setSelectedRange(NSRange(location: location, length: 0))
        container.typewriterMode = true
        let clip = container.scrollView.contentView
        let original = clip.bounds.minY
        container.renderSettings = EditorRenderSettings(bodyFontSize: 21, lineHeightMultiple: 1.6)
        XCTAssertGreaterThan(clip.bounds.minY, original + 30)
        XCTAssertEqual(clip.bounds.midY, try lineRect(in: view, at: location).midY, accuracy: 1)

        let readingLocation = (source as NSString).range(of: "Writing position 8.").location
        let readingLine = try lineRect(in: view, at: readingLocation)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: readingLine.midY))
        let visibleOffset = readingLine.minY - clip.bounds.minY
        container.renderSettings = EditorRenderSettings(bodyFontSize: 23, lineHeightMultiple: 1.6)
        XCTAssertEqual(try lineRect(in: view, at: readingLocation).minY - clip.bounds.minY, visibleOffset, accuracy: 1)
        XCTAssertEqual(view.selectedRange(), NSRange(location: location, length: 0))
    }

    func testTypewriterModeWaitsForMarkedTextToFinish() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = (1...50).map { "Paragraph \($0)." }.joined(separator: "\n\n")
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let location = (source as NSString).range(of: "Paragraph 28").location + 4
        view.setSelectedRange(NSRange(location: location, length: 0))
        view.setMarkedText(
            "候補",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: view.selectedRange()
        )
        XCTAssertTrue(view.hasMarkedText())
        let clip = container.scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 60))
        container.typewriterMode = true
        XCTAssertEqual(clip.bounds.minY, 60, accuracy: 1)

        view.unmarkText()
        await finishNativeInput()

        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(clip.bounds.midY, try lineRect(in: view, at: view.selectedRange().location).midY, accuracy: 1)
    }

    private func finishNativeInput() async {
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
    }

    private func lineRect(in view: MarkdownTextView, at location: Int) throws -> NSRect {
        let manager = try XCTUnwrap(view.layoutManager)
        let probe = NSRange(location: location, length: 1)
        manager.ensureLayout(forCharacterRange: probe)
        let glyph = manager.glyphIndexForCharacter(at: location)
        return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
    }
}
