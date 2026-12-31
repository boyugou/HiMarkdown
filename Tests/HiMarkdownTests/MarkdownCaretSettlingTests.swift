import SwiftUI
import XCTest
@testable import HiMarkdown

/// The editor moves a caret out of places where it must not rest: a hidden list marker, an
/// empty line between paragraphs, the rows behind a drawn table. AppKit has a rule of its
/// own: a caret never rests inside a composed character. The two must agree.
@MainActor
final class MarkdownCaretSettlingTests: XCTestCase {
    /// Text that joins the character before it, as each one appears in real documents.
    private static let joiningStarts = [
        "\u{301}accent", "\u{FE0F} emoji selector", "\u{E31}\u{E01} Thai", "\u{93F}\u{915} Hindi",
        "\u{200D}joiner", "\u{5B0}\u{5D0} Hebrew"
    ]

    func testACaretSettlesBesideTextThatJoinsTheMarker() {
        let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"
        for start in Self.joiningStarts {
            for before in ["- ", "- [ ] ", "1. ", "> ", "# ", "\n", table, "> [!NOTE]\n> ", "[TOC]\n", "---\n"] {
                let source = "First line\n\n\(before)\(start)\n\nLast line"
                withEditor(source) { textView in
                    let content = source as NSString
                    for location in 0...content.length {
                        textView.setSelectedRange(NSRange(location: location, length: 0))
                        let caret = textView.selectedRange().location
                        if caret < content.length {
                            XCTAssertEqual(
                                content.rangeOfComposedCharacterSequence(at: caret).location, caret,
                                "\(source.debugDescription) at \(location)"
                            )
                        }
                    }
                    XCTAssertEqual(textView.string, source)
                }
            }
        }
    }

    func testACaretInAHiddenMarkerMovesPastTheJoinedCharacter() {
        withEditor("Text\n\n- \u{301}abc\n\nEnd") { textView in
            textView.setSelectedRange(NSRange(location: 7, length: 0))
            XCTAssertEqual(textView.selectedRange().location, 9)
            textView.insertText("x", replacementRange: textView.selectedRange())
            XCTAssertEqual(textView.string, "Text\n\n- \u{301}xabc\n\nEnd")
        }
    }

    /// The caret rests before and after every visible letter, and nowhere in the hidden
    /// source between two blocks. Both directions stop at the same places.
    func testHorizontalArrowsStopAtTheSamePlacesInBothDirections() {
        let documents: [(source: String, stops: [Int])] = [
            ("On\n\nTo", [0, 1, 2, 4, 5, 6]),
            ("On\r\n\r\nTo", [0, 1, 2, 6, 7, 8]),
            ("On\n\n# To", [0, 1, 2, 6, 7, 8]),
            ("On\n\n> To", [0, 1, 2, 6, 7, 8]),
            ("On\n\n- To\n- Go", [0, 1, 2, 6, 7, 8, 11, 12, 13]),
            ("On\n\n- [x] To", [0, 1, 2, 10, 11, 12]),
            ("On\n\n---\n\nTo", [0, 1, 2, 9, 10, 11]),
            ("On\n\n| a |\n|---|\n| 1 |\n\nTo", [0, 1, 2, 23, 24, 25])
        ]
        let commands: [(Selector, Bool)] = [
            (#selector(NSResponder.moveRight(_:)), true), (#selector(NSResponder.moveForward(_:)), true),
            (#selector(NSResponder.moveLeft(_:)), false), (#selector(NSResponder.moveBackward(_:)), false)
        ]
        for (source, stops) in documents {
            for (command, forward) in commands {
                withEditor(source) { textView in
                    let visited = stopsReached(by: command, forward: forward, in: textView)
                    XCTAssertEqual(
                        visited,
                        forward ? stops : stops.reversed(),
                        "\(command) in \(source.debugDescription)"
                    )
                }
            }
        }
    }

    func testArrowsReturningToProseDoNotStrandTheNextKeyInsideFormatting() {
        for markup in [
            "[plan](docs/plan.md)", "[[Meeting|plan]]", "[**计划**](章.md)", "**Fri**", "`pwd`",
            "*yes*", "~~later~~", "==明天==", "***both***", "_later_", "[one](a)[two](b)"
        ] {
            let source = "See " + markup + " today"
            let item = (source as NSString).range(of: markup)
            for fromRight in [true, false] {
                withEditor(source) { view in
                    let edge = fromRight ? NSMaxRange(item) : item.location
                    let start = NSRange(location: edge + (fromRight ? 1 : -1), length: 0)
                    view.setSelectedRange(start)
                    renderAndLayOut(view)
                    if fromRight { view.moveLeft(nil) } else { view.moveRight(nil) }
                    renderAndLayOut(view)
                    XCTAssertEqual(view.selectedRange(), NSRange(location: edge, length: 0), source)
                    XCTAssertTrue(view.isConcealedMarkup(at: NSMaxRange(item) - 1), source)
                    if fromRight { view.moveRight(nil) } else { view.moveLeft(nil) }
                    renderAndLayOut(view)
                    XCTAssertEqual(view.selectedRange(), start, source)
                    view.insertText("!", replacementRange: view.selectedRange())
                    XCTAssertEqual(view.string, (source as NSString).replacingCharacters(in: start, with: "!"))
                }
            }
        }
    }

    func testReversingIntoAndOutOfFoldedTextRestoresTheProseCaret() {
        let left = #selector(NSResponder.moveLeft(_:)), right = #selector(NSResponder.moveRight(_:))
        let extendLeft = #selector(NSResponder.moveLeftAndModifySelection(_:))
        let extendRight = #selector(NSResponder.moveRightAndModifySelection(_:))
        for markup in ["[plan](docs/plan.md)", "[**计划**](章.md)", "**Fri**", "[[Meeting|plan]]", "~~done~~", "[🌳春](a)"] {
            for fromRight in [false, true] {
                let source = "See " + markup + " now"
                let edge = NSRange(location: 4 + (fromRight ? markup.utf16.count : 0), length: 0)
                for steps in [0, 1, 2] {
                    withEditor(source) { view in
                        view.setSelectedRange(edge)
                        renderAndLayOut(view)
                        let inward = steps == 0 ? left : extendLeft
                        let outward = steps == 0 ? right : extendRight
                        for reverse in [false, true] {
                            for _ in 0..<max(1, steps) {
                                view.doCommand(by: fromRight != reverse ? inward : outward)
                                renderAndLayOut(view)
                            }
                            if !reverse {
                                XCTAssertNotEqual(view.selectedRange(), edge)
                                XCTAssertEqual(view.selectedRange().length > 0, steps > 0)
                            }
                        }
                        XCTAssertEqual(view.selectedRange(), edge, "\(markup) from right \(fromRight), steps \(steps)")
                        view.insertText("!", replacementRange: view.selectedRange())
                        XCTAssertEqual(view.string, (source as NSString).replacingCharacters(in: edge, with: "!"))
                    }
                }
            }
        }
    }

    func testDeliberatelyEditingTheRevealedLinkAddressStillUsesItsLiteralOffsets() {
        let source = "See [plan](plan.md) now"
        withEditor(source) { view in
            view.setSelectedRange(NSRange(location: (source as NSString).range(of: " now").location, length: 0))
            renderAndLayOut(view)
            view.moveLeft(nil)
            renderAndLayOut(view)
            view.moveLeft(nil)
            view.moveRight(nil)
            view.moveRight(nil)
            view.moveRight(nil)
            view.insertText("new/", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, "See [plan](new/plan.md) now")
        }
    }

    func testASecondInwardKeyStillEditsTheLinkLabel() {
        let source = "See [plan](docs/plan.md) now"
        let label = (source as NSString).range(of: "plan")
        withEditor(source) { view in
            let end = (source as NSString).range(of: "now").location
            view.setSelectedRange(NSRange(location: end, length: 0))
            renderAndLayOut(view)
            view.moveLeft(nil)
            renderAndLayOut(view)
            view.moveLeft(nil)
            renderAndLayOut(view)
            XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(label), length: 0))
            XCTAssertFalse(view.isConcealedMarkup(at: end - 2))
            view.insertText("s", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, "See [plans](docs/plan.md) now")
        }
    }

    func testLinkedImageDoesNotExposeInvisibleAltTextToDeletion() {
        let item = "[![alt](missing-local.png)](x)"
        let source = "See " + item + " today"
        withEditor(source) { view in
            for caret in [4, 4 + item.utf16.count] {
                view.setSelectedRange(NSRange(location: caret, length: 0))
                renderAndLayOut(view)
                XCTAssertFalse(view.isConcealedMarkup(at: 4))
                XCTAssertFalse(view.isConcealedMarkup(at: 4 + item.utf16.count - 1))
                XCTAssertNil(view.foldedSpan(beside: caret, forward: caret == 4))
                let select = caret == 4
                    ? #selector(NSResponder.moveRightAndModifySelection(_:))
                    : #selector(NSResponder.moveLeftAndModifySelection(_:))
                view.doCommand(by: select)
                XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), caret == 4 ? "[" : ")")
            }
        }
    }

    func testAnEmptyLinkRemainsEditableFromTheEnd() {
        let source = "See [](docs/new.md)"
        withEditor(source) { view in
            view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
            renderAndLayOut(view)
            XCTAssertFalse(view.isConcealedMarkup(at: 4))
            view.moveLeft(nil)
            XCTAssertEqual(view.selectedRange().location, source.utf16.count - 1)
        }
    }

    func testMovingByWordLeavesAHiddenMarker() {
        withEditor("First\n\n- [x] task") { textView in
            textView.setSelectedRange(NSRange(location: 13, length: 0))
            textView.doCommand(by: #selector(NSResponder.moveWordLeft(_:)))
            XCTAssertEqual(textView.selectedRange().location, 5)
        }
    }

    /// Every press of an arrow key moves the caret, from one end of a document to the other.
    func testArrowKeysCrossRandomDocuments() {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["HIMARKDOWN_CARET_WALK_FIRST"].flatMap(UInt64.init) ?? 0
        let count = environment["HIMARKDOWN_CARET_WALK_COUNT"].flatMap(UInt64.init) ?? 6
        let commands: [(Selector, Bool)] = [
            (#selector(NSResponder.moveRight(_:)), true), (#selector(NSResponder.moveLeft(_:)), false),
            (#selector(NSResponder.moveDown(_:)), true), (#selector(NSResponder.moveUp(_:)), false)
        ]
        for seed in first..<(first + count) {
            let source = randomDocument(seed: seed)
            for (command, forward) in commands {
                withEditor(source) { textView in
                    let stops = stopsReached(by: command, forward: forward, in: textView)
                    let end = forward ? (source as NSString).length : 0
                    XCTAssertEqual(stops.last, end, "seed \(seed): \(command) stopped\n\(source.debugDescription)")
                    for (stop, next) in zip(stops, stops.dropFirst()) where (next > stop) != forward {
                        XCTFail("seed \(seed): \(command) went from \(stop) to \(next)\n\(source.debugDescription)")
                    }
                }
            }
        }
    }

    /// Presses a key until the caret stays where it is.
    private func stopsReached(by command: Selector, forward: Bool, in textView: MarkdownTextView) -> [Int] {
        let length = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(location: forward ? 0 : length, length: 0))
        renderAndLayOut(textView)
        var stops = [textView.selectedRange().location]
        while stops.count <= length + 1 {
            textView.doCommand(by: command)
            renderAndLayOut(textView)
            let next = textView.selectedRange().location
            if next == stops.last { break }
            stops.append(next)
        }
        return stops
    }

    private func randomDocument(seed: UInt64) -> String {
        var generator = SeededGenerator(state: seed &* 0x9E37_79B9_7F4A_7C15 &+ 0xCA2E7)
        let blocks = [
            "# Heading", "Setext\n===", "---", "Plain text", "", "", "**bold** and `code`",
            "*a* [link](https://x.example)",
            "- item", "- [x] task", "1. one", "> quote", "> [!NOTE]\n> body", "> | a | b |\n> |---|---|\n> | 1 | 2 |",
            "| A | B |\n|---|---|\n| 1 | 2 |", "```swift\nlet value = 1\n```", "```", "$$\nx = 1\n$$",
            "inline $x^2$ math",
            "<!-- comment -->", "    code", "Term\n: definition", "[^1]: note", "[TOC]", "![image](a.png)",
            "- \u{301}joined", "> \u{E31}joined", "\u{1F468}\u{200D}\u{1F469} family", "\u{4F60}\u{597D}"
        ]
        let middle = (0..<Int.random(in: 6...18, using: &generator))
            .map { _ in blocks.randomElement(using: &generator)! }
        return (["First line", ""] + middle + ["", "Last line"]).joined(separator: "\n")
    }

    /// What a window does between two key presses. The system finds the line above or below
    /// from the finished layout.
    private func renderAndLayOut(_ textView: MarkdownTextView) {
        textView.markdownContainer?.applyMarkdownRendering(preservingSelection: true)
        if let manager = textView.layoutManager, let textContainer = textView.textContainer {
            manager.ensureLayout(for: textContainer)
        }
    }

    private func withEditor(_ source: String, _ body: (MarkdownTextView) -> Void) {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        container.textView.delegate = coordinator
        container.updateText(source)
        renderAndLayOut(container.textView)
        withExtendedLifetime(coordinator) { body(container.textView) }
    }
}
