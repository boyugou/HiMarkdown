import AppKit
import XCTest
@testable import HiMarkdown

/// The contextual table toolbar is repositioned on every selection change that
/// lands in a table (`updateTableToolbar()` runs from the text view's
/// `didChangeSelection` delegate callback). Measuring its width there must not
/// force a `layoutSubtreeIfNeeded()` pass: the strip is an Auto Layout subtree
/// inside the springs-and-struts text view, and forcing its layout from that
/// callback could re-enter AppKit's in-flight window constraint update and drive
/// the runaway `_postWindowNeedsUpdateConstraints` recursion that crashed the app
/// during rapid clicking around a table/thematic-break region.
final class MarkdownTableToolbarLayoutTests: XCTestCase {

    @MainActor
    func testToolbarForTheFirstGridFitsInTheTopInset() async throws {
        for (source, carrier) in [("| Item | Value |\n| --- | --- |\n| One | 1 |", 0),
                                  ("> | Item | Value |\n> | --- | --- |\n> | One | 1 |", 2)] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            host.window.layoutIfNeeded()
            container.updateText(source)
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 1, displayColumn: 0))
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }

            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect
            let toolbar = try XCTUnwrap(view.tableToolbar)
            XCTAssertFalse(toolbar.isHidden)
            XCTAssertGreaterThanOrEqual(toolbar.frame.minY, view.bounds.minY)
            XCTAssertLessThanOrEqual(toolbar.frame.maxY, grid.minY - 4)
            let header = try XCTUnwrap(view.makeTableCellContext(carrierLocation: carrier, displayRow: 0, displayColumn: 0))
            XCTAssertFalse(toolbar.frame.contains(NSPoint(x: header.cellFrame.midX, y: header.cellFrame.midY)))
        }
    }

    @MainActor
    func testToolbarClearsWhenTheEditorChangesDocument() async throws {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let view = container.textView
        let source = "Before\n\n| A | B |\n| --- | --- |\n| One | Two |\n\nAfter"
        let session = UUID()
        container.installDocumentSession(session)
        container.updateText(source)
        view.setSelectedRange(NSRange(location: (source as NSString).range(of: "One").location, length: 0))
        view.updateTableToolbar()
        let toolbar = try XCTUnwrap(view.tableToolbar)
        XCTAssertFalse(toolbar.isHidden)
        XCTAssertTrue(container.tableContextAvailable)

        container.installDocumentSession(session)
        XCTAssertFalse(toolbar.isHidden)

        container.installDocumentSession(UUID())
        container.updateTextDeferringRender(source)
        XCTAssertTrue(toolbar.isHidden, "an identical document has its own table interaction")
        XCTAssertFalse(container.tableContextAvailable)
        var incomingAvailability: Bool?
        container.tableContextAvailabilityChanged = { incomingAvailability = $0 }
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(incomingAvailability, false)

        view.updateTableToolbar()
        XCTAssertFalse(toolbar.isHidden)
        container.updateTextDeferringRender("")
        container.sourceCodeMode = true
        XCTAssertTrue(toolbar.isHidden, "replacing the source clears the toolbar without waiting for typing")
        XCTAssertFalse(container.tableContextAvailable)
    }

    @MainActor
    func testFittingWidthDoesNotForceLayoutPass() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = host

        let toolbar = MarkdownTableToolbar(frame: .zero)
        host.addSubview(toolbar)
        host.layoutSubtreeIfNeeded()

        // Dirty the toolbar's layout, then measure. A forced `layoutSubtreeIfNeeded()`
        // would service and clear `needsLayout`; the cached width getter leaves it set.
        toolbar.needsLayout = true
        _ = toolbar.fittingWidth()
        XCTAssertTrue(toolbar.needsLayout, "fittingWidth() must not force a layout pass")
    }

    @MainActor
    func testFittingWidthKnownWithoutWindowMatchesLaidOutStrip() {
        // A freshly built strip, never in a window and never laid out, already
        // reports its width — proving the measurement does not depend on a layout
        // pass — and the value matches an in-window, laid-out strip.
        let fresh = MarkdownTableToolbar(frame: .zero)
        XCTAssertGreaterThan(fresh.fittingWidth(), 0)
        XCTAssertEqual(fresh.frame.width, fresh.fittingWidth(), accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(fresh.frame.height, 28)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = host
        let laidOut = MarkdownTableToolbar(frame: .zero)
        host.addSubview(laidOut)
        host.layoutSubtreeIfNeeded()

        XCTAssertEqual(fresh.fittingWidth(), laidOut.fittingWidth(), accuracy: 0.5)
    }

    @MainActor
    func testTableButtonsUseTheMenuCommandLabelsAndHelp() throws {
        let toolbar = MarkdownTableToolbar(frame: .zero)
        let stack = try XCTUnwrap(toolbar.subviews.first as? NSStackView)
        let buttons = stack.arrangedSubviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(buttons.count, 13)
        for button in buttons {
            let command = try XCTUnwrap(AppCommandDefinition.tableCommands.first {
                $0.notificationName?.rawValue == button.identifier?.rawValue
            })
            XCTAssertEqual(button.accessibilityLabel(), command.accessibilityLabel)
            XCTAssertEqual(button.toolTip, command.helpText)
        }
    }

    /// A button used to permanently `refusesFirstResponder`, which kept the
    /// editor focused on a click (so the notification's `isActiveEditor` gate
    /// passed) but also made every toolbar button unreachable via Tab under
    /// Full Keyboard Access. The fix lets a button become first responder —
    /// so Tab can reach it — and instead restores the text view as first
    /// responder from inside the action itself, before the command posts.
    @MainActor
    func testButtonActivationRestoresTextViewAsFirstResponderBeforePostingCommand() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = textView
        window.makeFirstResponder(textView)

        let toolbar = MarkdownTableToolbar(frame: .zero)
        textView.addSubview(toolbar)

        let stack = try XCTUnwrap(toolbar.subviews.first as? NSStackView)
        let button = try XCTUnwrap(stack.arrangedSubviews.compactMap { $0 as? NSButton }.first)

        XCTAssertTrue(button.acceptsFirstResponder, "a toolbar button must be Tab-reachable under Full Keyboard Access")

        // Simulate Tab landing on the button, then Space/Return activating it.
        XCTAssertTrue(window.makeFirstResponder(button))
        XCTAssertTrue(window.firstResponder === button)

        let posted = expectation(forNotification: .alignHiMarkdownTableColumnLeft, object: nil)

        _ = button.target?.perform(button.action, with: button)

        XCTAssertTrue(window.firstResponder === textView,
                      "first responder must be handed back to the text view before the command posts")
        wait(for: [posted], timeout: 1)
    }
}
