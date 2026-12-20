import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Chaos: a deterministic random walk over the container's editing surface
/// (typing through insertText, structured Return, backspace, list/task/style
/// toggles, renders, random caret moves). Every step must preserve the
/// source-fidelity invariants: the selection stays in bounds and no
/// presentation characters (U+FFFC attachments, U+2028 line separators)
/// leak into the storage string. The EditorKit calculators have their own
/// robustness suites; this walks the AppKit container glue the same way the
/// iOS twin walks the UIKit controller.
@MainActor
final class MarkdownContainerChaosTests: XCTestCase {
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    func testRandomEditWalkPreservesInvariants() {
        var rng = SeededGenerator(state: 0xC0FFEE)
        let container = MarkdownTextViewContainer()
        container
            .updateText(
                "# Chaos\n\n- [ ] task\n- item\n\n1. one\n2. two\n\n| A | B |\n|---|---|\n| a | b |\n\n`code` and **bold** text.\n"
            )
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        textView.textContainer?.size = NSSize(width: 760, height: 1_000_000)
        container.applyMarkdownRendering(preservingSelection: true)

        let typable = ["a", " ", "*", "(", ")", "-", "\"", "$", "[", "]", "#", "|", "`"]
        for step in 0..<400 {
            let length = (textView.string as NSString).length
            let caret = length == 0 ? 0 : Int.random(in: 0...length, using: &rng)
            textView.setSelectedRange(NSRange(location: caret, length: 0))

            switch Int.random(in: 0..<10, using: &rng) {
            case 0:
                if !container.applyReturnEdit(in: textView.selectedRange()) {
                    textView.insertText("\n", replacementRange: textView.selectedRange())
                }
            case 1 where caret > 0:
                textView.deleteBackward(nil)
            case 2:
                container.applyStrongStyle()
            case 3:
                container.applyUnorderedListEdit()
            case 4:
                container.applyTaskListEdit()
            case 5:
                container.applyMarkdownRendering(preservingSelection: true)
            default:
                let ch = typable[Int.random(in: 0..<typable.count, using: &rng)]
                textView.insertText(ch, replacementRange: textView.selectedRange())
            }

            let newLength = (textView.string as NSString).length
            let sel = textView.selectedRange()
            XCTAssertLessThanOrEqual(NSMaxRange(sel), newLength, "selection in bounds at step \(step)")
            XCTAssertFalse(
                textView.string.contains("\u{FFFC}"),
                "no attachment characters in the source at step \(step)"
            )
            XCTAssertFalse(
                textView.string.contains("\u{2028}"),
                "no line-separator characters at step \(step)"
            )
        }

        container.applyMarkdownRendering(preservingSelection: false)
        XCTAssertGreaterThanOrEqual((textView.string as NSString).length, 0)
    }
}
