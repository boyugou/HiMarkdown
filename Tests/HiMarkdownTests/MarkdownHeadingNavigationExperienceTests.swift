import AppKit
import MarkdownRender
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownHeadingNavigationExperienceTests: XCTestCase {
    private let earlier = Array(repeating: "A paragraph before the heading.\n\n", count: 26).joined()
    private let later = Array(repeating: "A paragraph after the heading.\n\n", count: 30).joined()

    func testOutlineClickBringsTheHeadingToAReadingPosition() throws {
        let source = "# Overview\n\n\(earlier)## Field notes\n\n\(later)"
        for theme: EditorTheme in [.daylight, .midnight] {
            let host = layOut(source, theme: theme)
            let heading = (source as NSString).range(of: "## Field notes")
            host.container.handleScrollToRange(Notification(
                name: .scrollToHiMarkdownRange,
                object: NSValue(range: heading)
            ))
            try assertNearViewportTop(heading.location, in: host.container)
            XCTAssertEqual(host.container.textView.selectedRange(), NSRange(location: NSMaxRange(heading), length: 0))
            try captureViewport(host.container, name: "heading-navigation-\(theme.name.lowercased())")
            try assertNearViewportTop(heading.location, in: host.container)
        }
    }

    func testContentsClickRemainsAtTheHeadingAfterATypewriterUpdate() async throws {
        var source = "[toc]\n\n\(earlier)## Field notes\n\n\(later)"
        let host = layOut(source)
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.typewriterMode = true
        let row = try XCTUnwrap(view.tableOfContentsRowDrawItems(in: view.visibleRect).first)
        let heading = row.row.entry.sourceLocation

        XCTAssertTrue(view.handleTableOfContentsClick(at: NSPoint(x: row.rect.midX, y: row.rect.midY)))
        try assertNearViewportTop(heading, in: container)
        let anchor = try XCTUnwrap(container.currentWritingViewportAnchor())
        XCTAssertEqual(container.sourceTextStorage.sourceLineStarts[anchor.sourceLine], heading)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        container.applyMarkdownRendering(preservingSelection: true)
        try assertNearViewportTop(heading, in: container)
        XCTAssertEqual(view.selectedRange().location, (source as NSString).range(of: "Field notes").location)
        XCTAssertEqual(view.string, source)
        NotificationCenter.default.post(
            name: NSScrollView.willStartLiveScrollNotification,
            object: container.scrollView
        )
        XCTAssertNil(container.currentWritingViewportAnchor())
    }

    func testLocalHeadingLinkKeepsTheZoomedHorizontalPosition() throws {
        let source = "[Jump to field notes](#field-notes-for-the-coastal-survey)\n\n\(earlier)## Field notes for the coastal survey\n\n\(later)"
        let host = layOut(source)
        let container = host.container
        container.ensureFullDocumentLayout()
        container.scrollView.allowsMagnification = true
        container.scrollView.setMagnification(2, centeredAt: .zero)
        container.layoutSubtreeIfNeeded()
        let clip = container.scrollView.contentView
        clip.scroll(to: clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 85, dy: 0)).origin)
        let x = clip.bounds.minX
        XCTAssertGreaterThan(x, 0)

        XCTAssertTrue(container.openLink(at: 3))
        let heading = (source as NSString).range(of: "## Field notes").location
        try assertNearViewportTop(heading, in: container)
        XCTAssertEqual(clip.bounds.minX, x, accuracy: 1)
    }

    func testOutlineJumpResolvesThePendingNarrowerColumn() throws {
        let prose = Array(
            repeating: "The field team will write down the wind speed and the tide height before setting out.\n\n",
            count: 24
        ).joined()
        let source = "# Overview\n\n\(prose)## Field notes\n\n\(later)"
        let host = layOut(source)
        let container = host.container
        container.isDeferringWidthTracking = true
        container.textView.textContainer?.widthTracksTextView = false
        host.window.setContentSize(NSSize(width: 340, height: 420))
        container.layoutSubtreeIfNeeded()
        let heading = (source as NSString).range(of: "## Field notes")
        container.handleScrollToRange(Notification(name: .scrollToHiMarkdownRange, object: NSValue(range: heading)))

        XCTAssertFalse(container.isDeferringWidthTracking)
        container.forceVisibleTextLayout()
        try assertNearViewportTop(heading.location, in: container)
    }

    func testOutlineJumpCommitsAnEarlierTableDraftAndFindsTheShiftedHeading() async throws {
        let intro = "# Overview\n\n"
        let table = "| Item | Detail |\n| --- | --- |\n| Camera | Charged |\n\n"
        let source = "\(intro)\(table)\(earlier)## Field notes\n\n\(later)"
        let host = layOut(source)
        let container = host.container
        let view = container.textView
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: intro.utf16.count, displayRow: 1, displayColumn: 0))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        input.selectAll(nil)
        input.insertText("Camera with a spare battery 📝", replacementRange: input.selectedRange())
        let heading = (source as NSString).range(of: "## Field notes")
        container.handleScrollToRange(Notification(name: .scrollToHiMarkdownRange, object: NSValue(range: heading)))

        let edited = source.replacingOccurrences(of: "Camera", with: "Camera with a spare battery 📝")
        let newHeading = (edited as NSString).range(of: "## Field notes")
        XCTAssertEqual(view.string, edited)
        XCTAssertNil(view.activeTableCellField)
        XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(newHeading), length: 0))
        XCTAssertTrue(host.window.firstResponder === view)
        try assertNearViewportTop(newHeading.location, in: container)
    }

    func testRepeatedPreviousHeadingPassesAConcealedMarker() {
        var source = "# Overview\n\n\(earlier)## Field notes\n\n\(later)"
        let host = layOut(source)
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))

        container.jumpToPreviousHeading()
        XCTAssertEqual(view.selectedRange().location, (source as NSString).range(of: "Field notes").location)
        container.jumpToPreviousHeading()
        XCTAssertEqual(view.selectedRange().location, (source as NSString).range(of: "Overview").location)
        XCTAssertEqual(view.string, source)
    }

    func testTypingAfterAnOutlineJumpKeepsSetextAndClosingHashesIntact() {
        for title in ["Field notes\n===", "## Field notes ##"] {
            let source = "\(earlier)\(title)\n\n\(later)"
            let host = layOut(source)
            let container = host.container
            let view = container.textView
            let heading = (source as NSString).range(of: title)
            container.handleScrollToRange(Notification(name: .scrollToHiMarkdownRange, object: NSValue(range: heading)))
            view.insertText("!", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, source.replacingOccurrences(of: "Field notes", with: "Field notes!"))
        }
    }

    private func layOut(_ source: String, theme: EditorTheme = .daylight) -> MarkdownTextViewFocusedEditor {
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.textView.layoutManager?.delegate = host.container.spellCheckLayoutDelegate
        host.container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.2,
            palette: ThemePalette(theme: theme)
        )
        host.container.updateText(source)
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        host.container.forceVisibleTextLayout()
        return host
    }

    private func captureViewport(_ container: MarkdownTextViewContainer, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_AFFORDANCES"] else { return }
        let documentRect = container.scrollView.documentVisibleRect.integral
        XCTAssertEqual(documentRect.minY, container.scrollView.contentView.bounds.minY, accuracy: 1)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(documentRect.width * 2), pixelsHigh: Int(documentRect.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        let graphics = context.cgContext
        graphics.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
        graphics.scaleBy(x: 2, y: -2)
        graphics.translateBy(x: -documentRect.minX, y: -documentRect.minY)
        let view = container.textView
        let manager = try XCTUnwrap(view.layoutManager)
        let visible = try XCTUnwrap(view.visibleCharacterRange(for: documentRect))
        let glyphs = manager.glyphRange(forCharacterRange: visible, actualCharacterRange: nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: graphics, flipped: true)
        view.drawEditorCanvasBackground(in: documentRect)
        view.drawBlockListHeadingDividers(in: documentRect)
        manager.drawGlyphs(forGlyphRange: glyphs, at: view.textContainerOrigin)
        NSGraphicsContext.restoreGraphicsState()
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
    }

    private func assertNearViewportTop(
        _ location: Int,
        in container: MarkdownTextViewContainer,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let view = container.textView
        let manager = try XCTUnwrap(view.layoutManager)
        let glyph = manager.glyphIndexForCharacter(at: location)
        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let offset = rect.minY + view.textContainerOrigin.y - container.scrollView.contentView.bounds.minY
        XCTAssertEqual(offset, 4, accuracy: 2, file: file, line: line)
    }
}
