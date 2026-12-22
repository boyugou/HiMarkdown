import AppKit
import XCTest
@testable import HiMarkdown

/// With a mouse, or "Always" in System Settings, scroll bars take space beside
/// the text instead of floating over it.
@MainActor
final class MarkdownLegacyScrollerLayoutTests: XCTestCase {
    private let source = """
    # Coastal survey

    A plan for four visits to the same stretch of shore, so that what we count in April can be compared with July.

    ## Choose a low tide

    Arrive ninety minutes before the lowest water. The outer ledge is dry for less than an hour, so it comes first.

    > [!TIP]
    > Check the swell as well as the tide. Six feet of swell covers the ledge even at low water.

    ## Lay out the route

    1. Take the cliff path down to **North shelf**.
    2. Cross the sand channel while it is ankle deep.
    3. Finish at the outer ledge and walk back along the beach.

    ## Count each station

    Photograph one square meter from directly above, then count what is inside the frame.
    """

    private func open(_ text: String, height: CGFloat) -> MarkdownTextViewFocusedEditor {
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.scrollView.scrollerStyle = .legacy
        host.window.setContentSize(NSSize(width: 700, height: height))
        host.container.layoutSubtreeIfNeeded()
        host.container.updateText(text)
        host.container.applyMarkdownRendering(preservingSelection: true)
        return host
    }

    /// The scroll bar appeared when the text was taller than the window. The
    /// narrower column discarded the layout, the estimate for the new layout fit
    /// the window again, the scroll bar went away, and so on without an end.
    func testLayoutEndsWhateverTheHeightOfTheWindow() throws {
        for height in stride(from: CGFloat(200), through: 900, by: 25) {
            let host = open(source, height: height)
            let view = host.container.textView
            let manager = try XCTUnwrap(view.layoutManager)
            manager.ensureLayout(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs))
            XCTAssertEqual(manager.firstUnlaidCharacterIndex(), source.utf16.count, "window height \(height)")
            var lastLine = -CGFloat.infinity
            manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) {
                line, _, _, _, _ in
                XCTAssertGreaterThanOrEqual(line.minY, lastLine, "lines overlap at window height \(height)")
                lastLine = line.maxY - 0.5
            }
        }
    }

    func testTextKeepsItsWidthWhenItOutgrowsTheWindow() {
        let host = open("One line.", height: 400)
        let width = host.container.scrollView.contentView.frame.width
        host.container.updateText(String(repeating: "Another paragraph.\n\n", count: 100))
        host.container.applyMarkdownRendering(preservingSelection: true)
        host.container.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.container.scrollView.contentView.frame.width, width)
        XCTAssertLessThan(width, host.container.bounds.width)
    }

    func testFloatingScrollBarsStillTakeNoSpace() {
        let host = open("One line.", height: 400)
        host.container.scrollView.scrollerStyle = .overlay
        host.container.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.container.scrollView.contentView.frame.width, host.container.bounds.width)
        XCTAssertTrue(host.container.scrollView.autohidesScrollers)
        host.container.scrollView.scrollerStyle = .legacy
        XCTAssertFalse(host.container.scrollView.autohidesScrollers)
    }
}
