import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownRenderedBlockDeletionTests: XCTestCase {
    func testBackspaceAfterFencedBlocksPreservesTheClosingBoundary() {
        let examples = [
            ["```swift", "let fruit = \"mango\"", "", "```"],
            ["~~~mermaid", "flowchart LR", "    A --> B", "~~~"],
            ["$$", "x^2 + y^2", "$$"],
            ["> ````swift", "> let input = \"example\"", "> ```", "> ````"]
        ]
        var source = ""
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let backspace = #selector(NSResponder.deleteBackward(_:))

        for newline in ["\n", "\r\n"] {
            for lines in examples {
                let block = lines.joined(separator: newline)
                let before = "Before." + newline + newline
                let after = "Afterward." + newline + newline + "Still prose."
                source = before + block + newline + newline + after
                container.updateText(source)
                view.setSelectedRange(NSRange(
                    location: (source as NSString).range(of: "Afterward.").location,
                    length: 0
                ))
                container.applyMarkdownRendering(preservingSelection: true)
                view.doCommand(by: backspace)
                let tight = before + block + newline + after
                XCTAssertEqual(source, tight, "A spare separator can be removed")
                view.doCommand(by: backspace)
                XCTAssertEqual(source, tight, "The newline that seals the fence must survive")
                let selection = (tight as NSString).range(of: block)
                XCTAssertEqual(view.selectedRange(), selection)
                guard source == tight, view.selectedRange() == selection else { continue }
                container.applyMarkdownRendering(preservingSelection: true)
                view.doCommand(by: backspace)
                XCTAssertEqual(source, before + after, "A subsequent delete removes only the selected block")
            }
        }
    }

    func testRemovingAnIndentedBlockTakesItsIndentation() throws {
        let image = "![Tide](image.png)"
        for (source, expected) in [
            ("- item\n  \(image)\n\nClosing\n", "- item\n\nClosing\n"),
            ("- item\r\n\r\n    \(image)\r\n\r\nClosing\r\n", "- item\r\n\r\nClosing\r\n"),
            ("  \(image)\n\nClosing\n", "Closing\n"),
            ("- item\n  \(image)", "- item")
        ] {
            let text = source as NSString
            let block = text.range(of: image)
            let action = MarkdownRenderedBlockDeletion.action(
                in: text, selection: block, forward: false,
                presentation: .init(
                    fencedBlock: { _, _ in nil }, renderedBlock: { _ in nil },
                    image: { NSLocationInRange($0, block) ? block : nil }
                )
            )
            guard case .remove(let edit)? = action else { XCTFail(source); continue }
            XCTAssertEqual(
                text.replacingCharacters(in: edit.replacementRange, with: edit.replacementString), expected
            )
        }
    }

    func testDeletingTowardARenderedBlockSelectsItBeforeRemovingIt() throws {
        let table = ["| Name | Note |", "| --- | --- |", "| Alpha | One |"]
        let examples = [["---"], ["[toc]"], table, Array(table.dropFirst()), table.map { "> " + $0 }]
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 700, height: 400))
        let view = container.textView
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }

        for newline in ["\n", "\r\n"] {
            let before = "## Before"
            let after = "After"
            let separation = newline + newline
            for rows in examples {
                let block = rows.joined(separator: newline)
                let original = before + separation + block + separation + after
                let ns = original as NSString
                let blockRange = ns.range(of: block)
                for forward in [false, true] {
                    source = original
                    container.updateText(source)
                    let caret = forward ? before.utf16.count : ns.range(of: after).location
                    view.setSelectedRange(NSRange(location: caret, length: 0))
                    container.applyMarkdownRendering(preservingSelection: true)
                    let command = forward
                        ? #selector(NSResponder.deleteForward(_:))
                        : #selector(NSResponder.deleteBackward(_:))
                    view.doCommand(by: command)
                    XCTAssertEqual(source, original, "The first press must leave \(block) intact")
                    XCTAssertEqual(view.selectedRange(), blockRange)
                    guard source == original, view.selectedRange() == blockRange else { continue }

                    container.applyMarkdownRendering(preservingSelection: true)
                    if rows.count > 1 {
                        XCTAssertEqual(
                            view.blockImageGlyphDrawRects().count,
                            1,
                            "Selecting the whole grid keeps it rendered"
                        )
                        XCTAssertTrue(view.tableToolbar?.isHidden ?? true)
                    }
                    view.doCommand(by: command)
                    XCTAssertEqual(source, before + separation + after)
                    XCTAssertEqual(view.selectedRange(), NSRange(location: blockRange.location, length: 0))
                }
            }
        }
    }

    func testForwardAndWordDeletionProtectFencesInVisualMode() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let block = "~~~txt\r\nbody\r\n~~~"
        let before = "Before."
        let after = "Afterward."

        for (spacing, command, forward) in [
            ("\r\n", #selector(NSResponder.deleteForward(_:)), true),
            ("\r\n\r\n", #selector(NSResponder.deleteWordForward(_:)), true),
            ("\r\n\r\n", #selector(NSResponder.deleteWordBackward(_:)), false)
        ] {
            let source = before + spacing + block + spacing + after
            container.updateText(source)
            let caret = forward ? before.utf16.count : (source as NSString).range(of: after).location
            view.setSelectedRange(NSRange(location: caret, length: 0))
            view.doCommand(by: command)
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: block))
        }

        container.sourceCodeMode = true
        let source = block + "\r\n" + after
        container.updateText(source)
        view.setSelectedRange(NSRange(location: (source as NSString).range(of: after).location, length: 0))
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(view.string, block + after)
    }

    func testRemovingAnEmptyLineNextToAFenceDoesNotSelectTheBlock() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        for newline in ["\n", "\r\n"] {
            let block = ["```text", "body", "```"].joined(separator: newline)
            for suffix in ["", newline + "Afterward."] {
                container.updateText(block + newline + suffix)
                view.setSelectedRange(NSRange(location: (block + newline).utf16.count, length: 0))
                view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
                XCTAssertEqual(view.string, block + suffix)
                XCTAssertEqual(view.selectedRange().length, 0)
            }
            container.updateText(newline + block)
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.doCommand(by: #selector(NSResponder.deleteForward(_:)))
            XCTAssertEqual(view.string, block)
            XCTAssertEqual(view.selectedRange().length, 0)
        }
    }

    func testDeleteAtTheInsideEdgesOfACodeFenceDoesNotJoinItsDelimiters() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        for quote in ["", "> "] {
            let block = "\(quote)```text\n\(quote)body\n\(quote)```"
            let source = block + "\nAfter."
            let body = (source as NSString).range(of: "body")
            for (command, caret) in [
                (#selector(NSResponder.deleteForward(_:)), body.upperBound),
                (#selector(NSResponder.deleteBackward(_:)), body.location)
            ] {
                container.updateText(source)
                view.setSelectedRange(NSRange(location: caret, length: 0))
                view.doCommand(by: command)
                XCTAssertEqual(view.string, source)
                XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: block))
            }
        }
    }

    func testForwardDeleteRefusesToIndentAFencePastItsLimit() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        for (spaces, indent) in [("    ", ""), (" ", "   ")] {
            let block = indent + "```text\nbody\n```"
            let source = spaces + "\n" + block + "\nAfter."
            container.updateText(source)
            view.setSelectedRange(NSRange(location: spaces.utf16.count, length: 0))
            view.doCommand(by: #selector(NSResponder.deleteForward(_:)))
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: block))
        }
    }

    func testSelectingACalloutFenceLeavesTheCalloutHeadingAndBodyIntact() {
        let block = "> ~~~txt\n> inside\n> ~~~"
        let before = "Intro.\n\n> [!NOTE]\n> Keep this."
        let after = "Outside the callout."
        let source = before + "\n" + block + "\n" + after
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        view.setSelectedRange(NSRange(location: (source as NSString).range(of: after).location, length: 0))
        let input = #selector(NSResponder.deleteBackward(_:))
        view.doCommand(by: input)

        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: block))
        view.doCommand(by: input)
        XCTAssertEqual(view.string, before + "\n\n" + after)
    }

    func testRemovingRenderedRulePreservesParagraphsAcrossASingleLineBreak() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }

        for ending in ["\n", "\r\n"] {
            for forward in [false, true] {
                let before = forward ? ending + ending : ending
                let after = forward ? ending : ending + ending
                let source = "Before" + before + "***" + after + "After"
                let caret = forward ? "Before".utf16.count : (source as NSString).range(of: "After").location
                container.updateText(source)
                view.setSelectedRange(NSRange(location: caret, length: 0))
                let command = forward
                    ? #selector(NSResponder.deleteForward(_:))
                    : #selector(NSResponder.deleteBackward(_:))

                view.doCommand(by: command)
                XCTAssertEqual(view.string, source)
                XCTAssertGreaterThan(view.selectedRange().length, 0)
                view.doCommand(by: command)

                XCTAssertEqual(view.string, "Before" + ending + ending + "After")
            }
        }
    }

    func testWordDeleteAtRenderedBoundaryUsesWholeBlockSelection() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let source = "## Before\n\n[toc]\n\nAfter"
        let ns = source as NSString
        for forward in [false, true] {
            container.updateText(source)
            let caret = forward ? 9 : ns.range(of: "After").location
            view.setSelectedRange(NSRange(location: caret, length: 0))
            let command = forward
                ? #selector(NSResponder.deleteWordForward(_:))
                : #selector(NSResponder.deleteWordBackward(_:))

            view.doCommand(by: command)
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), ns.range(of: "[toc]"))
            view.doCommand(by: command)

            XCTAssertEqual(view.string, "## Before\n\nAfter")
        }
    }

    func testAnEditedBlockDoesNotSelectProseUsingTheOldGridAttributes() {
        let table = "| A | B |\n| --- | --- |\n| One | Two |"
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let source = "Before\n\n" + table + "\n\nAfter"
        container.updateText(source)
        let tableRange = (source as NSString).range(of: table)

        container.sourceTextStorage.replaceCharacters(in: tableRange, with: "Replacement")
        view.setSelectedRange(NSRange(location: "Before".utf16.count, length: 0))
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)
        XCTAssertNotNil(view.frozenTableBlock(containing: tableRange.location))

        view.doCommand(by: #selector(NSResponder.deleteForward(_:)))

        XCTAssertEqual(view.string, "BeforeReplacement\n\nAfter")
        XCTAssertEqual(view.selectedRange().length, 0)
    }
}
