import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Reproduces, through the real container render+apply path, the "click into a
/// code block collapses the panel's bottom padding" defect: a caret entering a
/// fenced block triggers a selection-driven partial render whose windowed apply
/// must not drop the closing fence's paragraphSpacing.
@MainActor
final class MarkdownCodeFenceSpacingContainerTests: XCTestCase {
    private func closingFenceSpacing(_ container: MarkdownTextViewContainer) -> CGFloat {
        let s = container.textView.string as NSString
        let loc = s.range(of: "```", options: .backwards).location
        guard loc != NSNotFound, let storage = container.textView.textStorage, loc < storage.length,
              let style = storage.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle
        else { return -1 }
        return style.paragraphSpacing
    }

    private func type(_ text: String, at loc: Int, in container: MarkdownTextViewContainer) {
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: loc, length: 0), with: text)
        container.recordPendingSourceEdit(affectedRange: NSRange(location: loc, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
    }

    func testFenceSpacingSurvivesEditInsideCodeBlock() {
        let container = MarkdownTextViewContainer()
        let filler = String(repeating: "A filler paragraph of prose text here.\n\n", count: 12)
        let source = filler + "```swift\nlet x = 1\nlet y = 2\n```\n\n" + filler
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        let before = closingFenceSpacing(container)

        // Type a character INSIDE the code content — what the user does writing code.
        let editLoc = (container.textView.string as NSString).range(of: "let x").location + 3
        type("z", at: editLoc, in: container)
        let after = closingFenceSpacing(container)
        XCTAssertEqual(
            after,
            before,
            accuracy: 0.5,
            "closing fence spacing collapsed after editing inside the block: \(before) -> \(after)"
        )
    }

    func testFenceSpacingSurvivesEditOnFenceLine() {
        let container = MarkdownTextViewContainer()
        let filler = String(repeating: "A filler paragraph of prose text here.\n\n", count: 12)
        let source = filler + "```swift\nlet x = 1\n```\n\n" + filler
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        let before = closingFenceSpacing(container)

        // Type right after the opening fence's language (caret on the fence line).
        let editLoc = (container.textView.string as NSString).range(of: "```swift").location + "```swift".count
        type("3", at: editLoc, in: container)
        let after = closingFenceSpacing(container)
        XCTAssertEqual(
            after,
            before,
            accuracy: 0.5,
            "closing fence spacing collapsed after editing the fence line: \(before) -> \(after)"
        )
    }

    func testClosingFenceSpacingSurvivesNearbyEdit() {
        let container = MarkdownTextViewContainer()
        let source = "Above paragraph.\n\n```swift\nlet x = 1\nlet y = 2\n```\n\nBelow paragraph.\n"
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        func closeSpacing() -> CGFloat {
            let s = container.textView.string as NSString
            let loc = s.range(of: "```", options: .backwards).location
            guard loc != NSNotFound, let storage = container.textView.textStorage, loc < storage.length,
                  let style = storage.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle
            else { return -1 }
            return style.paragraphSpacing
        }
        let before = closeSpacing()

        // Type a character into the paragraph AFTER the code block — the
        // incremental-render path the live editor takes on every keystroke.
        let editLoc = (container.textView.string as NSString).range(of: "Below").location
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: editLoc, length: 0), with: "X")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: editLoc, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let after = closeSpacing()

        XCTAssertEqual(
            after,
            before,
            accuracy: 0.5,
            "closing fence spacing collapsed after a nearby edit: \(before) -> \(after)"
        )
    }

    /// The panel renderer groups `.hiMarkdownCodeBlock` runs by `blockOriginID`,
    /// so a fenced block stays one panel only while its opening fence, content,
    /// and closing fence all carry the SAME background instance. A selection-only
    /// partial render (caret entry) styles blocks source-ordered, running the
    /// closing `.fencedCodeDelimiter` after the content block; if that delimiter is
    /// allowed to re-stamp the fence with the default background instance, the
    /// panel's run shrinks to content-only and its interior padding collapses
    /// against the excluded fence lines. Assert the whole block keeps one
    /// `blockOriginID` after the caret enters it.
    func testCodeBlockPanelRunStaysUnifiedAfterCaretEntry() {
        let container = MarkdownTextViewContainer()
        let filler = String(repeating: "A filler paragraph of prose text here.\n\n", count: 12)
        let source = filler + "```swift\nlet x = 1\nlet y = 2\n```\n\n" + filler
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let ns = source as NSString
        let openLoc = ns.range(of: "```swift").location
        let closeLoc = ns.range(of: "```", options: .backwards).location
        let contentLoc = ns.range(of: "let x").location

        func originIDs() -> (open: Int?, content: Int?, close: Int?) {
            guard let storage = container.textView.textStorage else { return (nil, nil, nil) }
            func id(at loc: Int) -> Int? {
                guard loc < storage.length,
                      let bg = storage.attribute(
                          .hiMarkdownCodeBlock,
                          at: loc,
                          effectiveRange: nil
                      ) as? MarkdownCodeBlockBackground
                else { return nil }
                return bg.blockOriginID
            }
            return (id(at: openLoc), id(at: contentLoc), id(at: closeLoc))
        }

        let before = originIDs()
        XCTAssertNotNil(before.open)
        XCTAssertEqual(before.open, before.content, "fences and content must share one panel instance at rest")
        XCTAssertEqual(before.open, before.close, "fences and content must share one panel instance at rest")

        // Move the caret onto a code content line — the partial-render click path.
        container.textView.setSelectedRange(NSRange(location: contentLoc + 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let after = originIDs()
        XCTAssertEqual(
            after.open,
            after.content,
            "opening fence split off the panel after caret entry: \(String(describing: after))"
        )
        XCTAssertEqual(
            after.close,
            after.content,
            "closing fence split off the panel after caret entry: \(String(describing: after))"
        )
        XCTAssertEqual(
            after.content,
            before.content,
            "panel instance id changed across the partial render"
        )
    }

    func testClosingFenceSpacingSurvivesCaretEntry() {
        let container = MarkdownTextViewContainer()
        // Filler so the code block is a small fraction of the document — that is
        // what makes the caret move take the selection-only PARTIAL apply path
        // (the window must be < fullRange - 32) instead of a full re-render.
        let filler = String(repeating: "A filler paragraph of prose text here.\n\n", count: 12)
        let source = filler + "```swift\nlet x = 1\nlet y = 2\n```\n\n" + filler
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let ns = source as NSString
        let closeLoc = ns.range(of: "```", options: .backwards).location
        let openLoc = ns.range(of: "```swift").location
        func spacing(at loc: Int, _ key: (NSParagraphStyle) -> CGFloat) -> CGFloat {
            guard let storage = container.textView.textStorage, loc < storage.length,
                  let style = storage.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle
            else { return -1 }
            return key(style)
        }

        let beforeClose = spacing(at: closeLoc) { $0.paragraphSpacing }
        let beforeOpen = spacing(at: openLoc) { $0.paragraphSpacingBefore }

        // Move the caret onto a code content line — the click path.
        let caret = ns.range(of: "let x").location + 1
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let afterClose = spacing(at: closeLoc) { $0.paragraphSpacing }
        let afterOpen = spacing(at: openLoc) { $0.paragraphSpacingBefore }

        XCTAssertEqual(
            afterClose,
            beforeClose,
            accuracy: 0.5,
            "closing fence paragraphSpacing collapsed on caret entry: \(beforeClose) -> \(afterClose)"
        )
        XCTAssertEqual(
            afterOpen,
            beforeOpen,
            accuracy: 0.5,
            "opening fence paragraphSpacingBefore collapsed on caret entry: \(beforeOpen) -> \(afterOpen)"
        )
    }
}
