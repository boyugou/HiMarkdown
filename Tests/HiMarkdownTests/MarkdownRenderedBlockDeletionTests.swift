import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownRenderedBlockDeletionTests: XCTestCase {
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
                    let command = forward ? #selector(NSResponder.deleteForward(_:)) : #selector(NSResponder.deleteBackward(_:))
                    view.doCommand(by: command)
                    XCTAssertEqual(source, original, "The first press must leave \(block) intact")
                    XCTAssertEqual(view.selectedRange(), blockRange)
                    guard source == original, view.selectedRange() == blockRange else { continue }

                    container.applyMarkdownRendering(preservingSelection: true)
                    if rows.count > 1 {
                        XCTAssertEqual(view.blockImageGlyphDrawRects().count, 1, "Selecting the whole grid keeps it rendered")
                        XCTAssertTrue(view.tableToolbar?.isHidden ?? true)
                    }
                    view.doCommand(by: command)
                    XCTAssertEqual(source, before + separation + after)
                    XCTAssertEqual(view.selectedRange(), NSRange(location: blockRange.location, length: 0))
                }
            }
        }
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
                let command = forward ? #selector(NSResponder.deleteForward(_:)) : #selector(NSResponder.deleteBackward(_:))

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
            let command = forward ? #selector(NSResponder.deleteWordForward(_:)) : #selector(NSResponder.deleteWordBackward(_:))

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
