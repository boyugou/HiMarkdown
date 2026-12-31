import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

/// Deleting a word or a line from the caret follows the displayed text. No `**` stays behind
/// without its partner, and none stays around nothing. The caret stands at `^`.
@MainActor
final class MarkdownCaretDeletionTests: XCTestCase {
    private static let wordBack = #selector(NSResponder.deleteWordBackward(_:))
    private static let wordForward = #selector(NSResponder.deleteWordForward(_:))
    private static let lineStart = #selector(NSResponder.deleteToBeginningOfLine(_:))
    private static let lineEnd = #selector(NSResponder.deleteToEndOfLine(_:))
    private static let back = #selector(NSResponder.deleteBackward(_:))

    func testDeletingBesideFoldedTextEditsTheVisibleCharacter() {
        assertDeletions(Self.back, [
            ("See [plan](docs/plan.md)^ today", "See [pla^](docs/plan.md) today"),
            ("See [👨‍👦](d)^ now", "See [^](d) now"),
            ("See [**计划**](d)^ now", "See [**计^**](d) now"),
            ("See [**x**](d)^ now", "See [^](d) now"),
            ("See [**x^**](d) now", "See [^](d) now"),
            ("See [cafe\u{301}](d)^ now", "See [caf^](d) now"),
            ("Due **Fri**^ noon", "Due **Fr^** noon"),
            ("Run `pwd`^ first", "Run `pw^` first")
        ])
        assertDeletions(#selector(NSResponder.deleteForward(_:)), [
            ("See ^[plan](docs/plan.md) today", "See [^lan](docs/plan.md) today"),
            ("See ^[👩🏽‍💻x](d) now", "See [^x](d) now"),
            ("See ^[~~🇧🇷~~](d) now", "See [^](d) now"),
            ("Due ^**Fri** noon", "Due **^ri** noon")
        ])
    }

    func testTwoDeletesBeforeTheNextRenderKeepTheDestinationAndDelimiters() {
        for (before, after) in [
            ("See [plan](plan.md)^ now", "See [pla^](plan.md) now"),
            ("See [**计划**](d)^ now", "See [**计^**](d) now"),
            ("See **Fri**^ now", "See **Fr^** now"),
            ("See [🌳](d)^ now", "See [^](d) now")
        ] {
            let editor = editor(before)
            let view = editor.container.textView
            view.insertText(" ", replacementRange: view.selectedRange())
            view.doCommand(by: Self.back)
            view.doCommand(by: Self.back)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(marking(editor.container), after, before)
        }
    }

    func testExtendingIntoALinkSelectsItsLabel() {
        for (before, command, selected, after) in [
            (
                "See [plan](docs/plan.md)^ now",
                #selector(NSResponder.moveLeftAndModifySelection(_:)),
                "n",
                "See [plaQ](docs/plan.md) now"
            ),
            (
                "See ^[plan](docs/plan.md) now",
                #selector(NSResponder.moveRightAndModifySelection(_:)),
                "p",
                "See [Qlan](docs/plan.md) now"
            ),
            (
                "See [👩🏽‍💻](d)^ now",
                #selector(NSResponder.moveLeftAndModifySelection(_:)),
                "👩🏽‍💻",
                "See [Q](d) now"
            )
        ] {
            let editor = editor(before)
            let view = editor.container.textView
            view.doCommand(by: command)
            XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), selected)
            view.insertText("Q", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, after)
        }
    }

    func testWordMovementCrossesTheLabelWithoutEnteringItsAddress() {
        let left = #selector(NSResponder.moveWordLeft(_:))
        let right = #selector(NSResponder.moveWordRight(_:))
        for (before, command, expected) in [
            ("See [plan](docs/plan.md)^ now", left, "See ^[plan](docs/plan.md) now"),
            ("See ^[plan](docs/plan.md) now", right, "See [plan](docs/plan.md)^ now"),
            ("See ^[[Trip|sky]] now", right, "See [[Trip|sky]]^ now"),
            ("See [[Trip|sky]]^ now", left, "See ^[[Trip|sky]] now"),
            ("See [two words](d)^ now", left, "See [two ^words](d) now"),
            ("See ^[two words](d) now", right, "See [two^ words](d) now"),
            ("See [**plan**](d)^ now", left, "See ^[**plan**](d) now"),
            ("See ^~~plan~~ now", right, "See ~~plan~~^ now")
        ] {
            let editor = editor(before)
            perform(command, in: editor)
            XCTAssertEqual(marking(editor.container), expected, before)
            perform(command == left ? right : left, in: editor)
            XCTAssertEqual(marking(editor.container), before, expected)
        }
    }

    func testSelectingAWordOnlyReplacesTheLabelAndReversesBackIntoProse() {
        let left = #selector(NSResponder.moveWordLeftAndModifySelection(_:))
        let right = #selector(NSResponder.moveWordRightAndModifySelection(_:))
        for (before, command, word, after) in [
            ("See [plan](docs/plan.md)^ now", left, "plan", "See [Q](docs/plan.md) now"),
            ("See ^[plan](docs/plan.md) now", right, "plan", "See [Q](docs/plan.md) now"),
            ("See ^[[Trip|sky]] now", right, "sky", "See [[Trip|Q]] now"),
            ("See [[Trip|sky]]^ now", left, "sky", "See [[Trip|Q]] now"),
            ("See [two words](d)^ now", left, "words", "See [two Q](d) now"),
            ("See ^[two words](d) now", right, "two", "See [Q words](d) now"),
            ("See [**plan**](d)^ now", left, "plan", "See [**Q**](d) now"),
            ("See ^~~plan~~ now", right, "plan", "See ~~Q~~ now")
        ] {
            let editor = editor(before)
            let view = editor.container.textView
            view.doCommand(by: command)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), word, before)
            view.doCommand(by: command == left ? right : left)
            XCTAssertEqual(view.selectedRange().length, 0, before)
            XCTAssertEqual(marking(editor.container), before)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            view.doCommand(by: command)
            view.insertText("Q", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, after, before)
        }
    }

    func testDeletingAWordTakesItsMarkup() {
        assertDeletions(Self.wordBack, [
            ("Some **bold**^ word.", "Some ^ word."),
            ("Some **bold^** word.", "Some ^ word."),
            ("Some **two words**^ here.", "Some **two** ^ here."),
            ("Some **two words^** here.", "Some **two ^** here."),
            ("Some **^bold** word.", "^**bold** word."),
            ("Some ~~old~~^ x.", "Some ^ x."),
            ("Some ~~^old~~ x.", "^~~old~~ x."),
            ("Some `code`^ word.", "Some ^ word."),
            ("Some <u>under</u>^ word.", "Some ^ word."),
            ("Some [link^](https://a.b) word.", "Some ^ word."),
            ("Some **_b^_** c", "Some ^ c"),
            ("Some **`x^`** c", "Some ^ c"),
            ("Some plain^ word.", "Some ^ word.")
        ])
        assertDeletions(Self.wordForward, [
            ("Some ^**bold** word.", "Some ^ word."),
            ("Some **^bold** word.", "Some ^ word."),
            ("Some **bold^** word here.", "Some **bold**^ here."),
            ("Some [link^](https://a.b) word here.", "Some [link](https://a.b)^ here."),
            ("Some **`x^`** word here", "Some **`x`**^ here"),
            ("Some $x^$ word here.", "Some $x$^ here.")
        ])
    }

    func testDeletingOneWordOfAWikiLabelKeepsTheRestAndItsDestination() {
        assertDeletions(Self.wordBack, [
            ("See [[Trip|blue sky]]^ today", "See [[Trip|blue]] ^ today"),
            ("See [[Trip|blue sky]] ^today", "See [[Trip|blue]] ^today"),
            ("See **[[Trip|blue sky]]**^ today", "See **[[Trip|blue]]** ^ today"),
            ("See [[blue sky]]^ today", "See [[blue]] ^ today")
        ])
        assertDeletions(Self.wordForward, [
            ("See ^[[Trip|blue sky]] today", "See ^ [[Trip|sky]] today"),
            ("See^ [[Trip|blue sky]] today", "See^ [[Trip|sky]] today"),
            ("See ^**[[Trip|blue sky]]** today", "See ^ **[[Trip|sky]]** today")
        ])
    }

    func testWordDeletionStopsWhereSelectionDoesAtAdjacentFormats() {
        for (phrase, before, after) in [
            ("[sun](d)rise", "[sun](d)", "rise"),
            ("sun[rise](d)", "sun", "[rise](d)"),
            ("[sun](d)[rise](e)", "[sun](d)", "[rise](e)"),
            ("**sun**rise", "**sun**", "rise"),
            ("[[Day|sun]]rise", "[[Day|sun]]", "rise")
        ] {
            let original = "See \(phrase) now"
            for forward in [false, true] {
                let start = forward ? "See ^\(phrase) now" : "See \(phrase)^ now"
                let result = forward ? "See \(after) now" : "See \(before) now"
                let host = editor(start)
                perform(forward ? Self.wordForward : Self.wordBack, in: host)
                XCTAssertEqual(host.container.textView.string, result, start)
                host.container.textView.undoManager?.undo()
                XCTAssertEqual(host.container.textView.string, original, start)
                let other = editor(start)
                let view = other.container.textView
                view.doCommand(
                    by: forward
                        ? #selector(NSResponder.moveWordRightAndModifySelection(_:))
                        : #selector(NSResponder.moveWordLeftAndModifySelection(_:))
                )
                other.container.applyMarkdownRendering(preservingSelection: true)
                view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
                XCTAssertEqual(other.container.textView.string, result, start)
            }
        }
    }

    func testRapidSelectionAfterAParagraphJumpEditsTheLabelAndNeverItsAddress() {
        for (before, after) in [
            ("[[New York^|sky]]", "[[New York|day]]"),
            ("[sky](plans/nig^ht.md)", "[day](plans/night.md)"),
            ("[**sk^y**](plans/night.md)", "[**day**](plans/night.md)"),
            ("~~sk^y~~", "~~day~~")
        ] {
            for forward in [true, false] {
                let host = editor(before)
                let view = host.container.textView
                view.doCommand(
                    by: forward
                        ? #selector(NSResponder.moveToBeginningOfParagraph(_:))
                        : #selector(NSResponder.moveToEndOfParagraph(_:))
                )
                view.doCommand(
                    by: forward
                        ? #selector(NSResponder.moveWordRightAndModifySelection(_:))
                        : #selector(NSResponder.moveWordLeftAndModifySelection(_:))
                )
                XCTAssertEqual((view.string as NSString).substring(with: view.selectedRange()), "sky", before)
                view.insertText("day", replacementRange: NSRange(location: NSNotFound, length: 0))
                XCTAssertEqual(view.string, after, before)
            }
        }
    }

    func testWordSelectionAcrossTrailingSpaceDoesNotStopInsideARevealedAddress() {
        for gap in [" ", "\t", "\u{3000}"] {
            let host = editor("See [night](plans/nig^ht.md)" + gap)
            let view = host.container.textView
            view.doCommand(by: #selector(NSResponder.moveToEndOfParagraph(_:)))
            view.doCommand(by: #selector(NSResponder.moveWordLeftAndModifySelection(_:)))
            XCTAssertEqual(
                (view.string as NSString).substring(with: view.selectedRange()),
                "[night](plans/night.md)" + gap
            )
            view.insertText("tomorrow", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, "See tomorrow")
        }
    }

    func testWordSelectionAcrossTheGapBesideAPictureTakesItsEntireSource() {
        for forward in [true, false] {
            let host = editor(forward ? "  ![sky](folder/a^.png) today" : "See ![sky](folder/a^.png)  ")
            let view = host.container.textView
            view.doCommand(
                by: forward
                    ? #selector(NSResponder.moveToBeginningOfParagraph(_:))
                    : #selector(NSResponder.moveToEndOfParagraph(_:))
            )
            view.doCommand(
                by: forward
                    ? #selector(NSResponder.moveWordRightAndModifySelection(_:))
                    : #selector(NSResponder.moveWordLeftAndModifySelection(_:))
            )
            let selected = (view.string as NSString).substring(with: view.selectedRange())
            XCTAssertEqual(selected, forward ? "  ![sky](folder/a.png)" : "![sky](folder/a.png)  ")
            view.insertText("sky", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, forward ? "sky today" : "See sky")
        }
    }

    func testRapidWordDeletionAfterAParagraphJumpTakesTheWholeLink() {
        let host = editor("See [sky](plans/nig^ht.md)")
        let view = host.container.textView
        view.doCommand(by: #selector(NSResponder.moveToEndOfParagraph(_:)))
        view.doCommand(by: Self.wordBack)
        XCTAssertEqual(view.string, "See ")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "See [sky](plans/night.md)")
    }

    func testDeletingAWordInARevealedWikiTargetKeepsEditingThatTarget() {
        assertDeletions(Self.wordBack, [
            ("See [[New York^|sky]] today", "See [[New ^|sky]] today")
        ])
        assertDeletions(Self.wordForward, [
            ("See [[New ^York|sky]] today", "See [[New ^|sky]] today")
        ])
    }

    func testWordDeletionSelectsAnIndivisibleItemRatherThanTearingOffOneEnd() {
        for item in [
            "<https://example.org/path>", "[blue [sky]](notes/day.md)",
            "![blue sky](image.png)", "[![blue sky](image.png)](notes/day.md)"
        ] {
            for (command, marked) in [
                (Self.wordBack, "See \(item)^ today"),
                (Self.wordForward, "See ^\(item) today")
            ] {
                let host = editor(marked)
                let view = host.container.textView
                perform(command, in: host)
                XCTAssertEqual(view.string, "See \(item) today", marked)
                XCTAssertEqual(view.selectedRange(), (view.string as NSString).range(of: item), marked)
                perform(command, in: host)
                XCTAssertEqual(view.string, "See  today", marked)
                view.undoManager?.undo()
                XCTAssertEqual(view.string, "See \(item) today", marked)
            }
        }
    }

    func testFormattedWordDeletionFollowsAppKitAcrossComposedCharacters() {
        assertDeletions(Self.wordBack, [
            ("One **𝘧𝘰𝘰**^ two", "One ^ two"),
            ("One **𝘧𝘰𝘰 bar**^ two", "One **𝘧𝘰𝘰** ^ two")
        ])
        for word in ["e\u{301}tude", "𠮷野家", "👩🏽‍🚀", "🌊🌊", "𝘧𝘰𝘰", "中文💬", "قلم"] {
            let visible = NSAttributedString(string: "One \(word) two")
            for forward in [false, true] {
                let caret = 4 + (forward ? 0 : word.utf16.count)
                let edge = visible.nextWord(from: caret, forward: forward)
                let removed = NSRange(location: min(caret, edge), length: abs(edge - caret))
                let expected = (visible.string as NSString).replacingCharacters(in: removed, with: "^")
                let original = forward ? "One ^**\(word)** two" : "One **\(word)**^ two"
                let host = editor(original)
                perform(forward ? Self.wordForward : Self.wordBack, in: host)
                let result = marking(host.container).replacingOccurrences(of: "**", with: "")
                XCTAssertEqual(result, expected, original)
            }
        }
    }

    func testDeletingALineKeepsTheRestFormatted() {
        assertDeletions(Self.lineStart, [
            ("Some **bo^ld** word.", "^**ld** word."),
            ("Some **bold^** word.", "^ word."),
            ("Some **bold**^ word.", "^ word."),
            ("Some [two ^words](https://a.b) here.", "^[words](https://a.b) here.")
        ])
        assertDeletions(Self.lineEnd, [
            ("Some **bo^ld** word.", "Some **bo**^"),
            ("Some **^bold** word.", "Some ^"),
            ("Some **bold^** word.", "Some **bold**^"),
            ("**One^**", "**One**^")
        ])
    }

    func testDeletingTheLastCharacterTakesTheMarkupButKeepsALinkAddress() {
        assertDeletions(Self.back, [
            ("Some **b^** word.", "Some ^ word."),
            ("**b^**", "^"),
            ("Some ***b^*** word.", "Some ^ word."),
            ("Some **bo^** word.", "Some **b^** word."),
            ("Some **b**^ word.", "Some ^ word."),
            // From inside the visible closing pair, edit the marker itself.
            ("Some **b*^* word.", "Some **b^* word."),
            ("Some [l^](https://a.b) word.", "Some [^](https://a.b) word.")
        ])
    }

    func testTypingAfterDeletingFormattedTextGoesOnInItsFormat() {
        for (marked, command, expected) in [
            ("Some **bold^** word.", Self.wordBack, "Some **new^** word."),
            ("Some **b^** word.", Self.back, "Some **new^** word."),
            ("Some ***both^*** word.", Self.wordBack, "Some ***new^*** word."),
            // Behind the bold word, typing was not bold.
            ("Some **b**^ word.", Self.back, "Some new^ word."),
            ("Some **bold**^ word.", Self.wordBack, "Some new^ word.")
        ] {
            let editor = editor(marked)
            perform(command, in: editor)
            for key in ["n", "e", "w"] {
                editor.container.textView.insertText(key, replacementRange: NSRange(location: NSNotFound, length: 0))
                editor.container.applyMarkdownRendering(preservingSelection: true)
            }
            XCTAssertEqual(marking(editor.container), expected, marked)
        }
    }

    func testDeletingALineBreakJoinsTheDisplayedLines() {
        let commands = [
            #selector(NSResponder.deleteForward(_:)), Self.wordForward, Self.lineEnd,
            #selector(NSResponder.deleteToEndOfParagraph(_:))
        ]
        for command in commands {
            assertDeletions(command, [
                ("- a^\n- b", "- a^b"), ("1. a^\n2. b\n3. c", "1. a^b\n2. c"), ("- [ ] a^\n- [ ] b", "- [ ] a^b"),
                ("> a^\n> b", "> a^b"), ("a^\n\n# H", "a^H"), ("a^\n\n1. b\n2. c", "a^b\n\n1. c"),
                ("> [!NOTE]^\n> b", "> [!NOTE]^\n> b"), ("a^\n\n> [!NOTE]\n> b", "a^\n\n> [!NOTE]\n> b")
            ])
        }
        // The caret stays at the end of its text and does not move into the block below.
        assertDeletions(commands[0], [("a^\n\n```\nc\n```", "a^\n```\nc\n```")])
        assertDeletions(Self.back, [("- a\n\n^b", "- a^b"), ("# H\n\n^b", "# H^b"), ("- a\n- ^b", "- a\n\n^b")])
        // These took the word above, or left the text inside the item above.
        for command in [Self.wordBack, Self.lineStart, #selector(NSResponder.deleteToBeginningOfParagraph(_:))] {
            assertDeletions(command, [
                ("- a\n- ^b", "- a\n\n^b"), ("- a\n  - ^b", "- a\n- ^b"), ("> a\n> ^b", "> a\n\n^b"),
                ("a\n\n# ^H", "a\n\n^H")
            ])
        }
    }

    func testReplacingSelectedLinesLeavesNoMarkerBehind() {
        // The selection is between `{` and `}`, and the caret ends at `^`.
        for (marked, text, expected) in [
            ("- a\n- {b\n}- c", "", "- a\n- ^c"), ("- a\n- {b\n}- c", "x", "- a\n- x^c"),
            ("- a\n- b{b\n}- [ ] c", "", "- a\n- b^c"), ("> a\n> {b\n}> c", "", "> a\n> ^c"),
            ("- a\n- {**b**\n}- c", "", "- a\n- ^c"), ("- a\n- {b\n}\n| x |\n| - |", "", "- a\n- ^\n| x |\n| - |"),
            ("- a\n- {b\n}| x |\n| - |", "", "- a\n- ^\n| x |\n| - |"),
            ("```\n- {b\n}- c\n```", "", "```\n- ^- c\n```"),
            ("a\n: b{b\n}- c", "", "a\n: b^c"), ("a{b\n: c\n}# d", "", "a^d"),
            // The numbers below a deleted item follow.
            ("1. a\n{2. b\n}3. c\n4. d", "", "1. a\n^2. c\n3. d"),
            ("1. a\n2. {b\n3. }c\n4. d", "", "1. a\n2. ^c\n3. d"),
            ("1. a{\n2. b}\n3. c", "", "1. a^\n2. c"), ("a {b\n\nc} d", "", "a ^ d")
        ] {
            let start = (marked as NSString).range(of: "{").location
            let end = (marked as NSString).range(of: "}").location - 1
            let editor = editor(marked.filter { !"{}".contains($0) } + "^")
            let source = editor.container.textView.string
            let view = editor.container.textView
            view.setSelectedRange(NSRange(location: start, length: end - start))
            if text.isEmpty {
                perform(Self.back, in: editor)
            } else {
                view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            XCTAssertEqual(marking(editor.container), expected, marked)
            view.undoManager?.undo()
            XCTAssertEqual(view.string, source)
        }
    }

    func testCuttingAndPastingOverSelectedLinesLeavesNoMarkerBehind() throws {
        for (pasted, expected) in [
            (nil, "- a\n- ^c"), ("x", "- a\n- x^c"), ("x\n- y", "- a\n- x\n- y^c"),
            // Text that ends its own line keeps the marker of the next one.
            ("x\n", "- a\n- x\n^- c")
        ] as [(String?, String)] {
            let editor = editor("- a\n- b\n- c^")
            let view = editor.container.textView
            view.setSelectedRange(NSRange(location: 6, length: 2))
            if let pasted {
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                board.setString(pasted, forType: .string)
                XCTAssertTrue(editor.container.pastePlainText(from: board))
            } else {
                let plan = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
                XCTAssertTrue(editor.container.deleteSelectedSource(using: plan))
            }
            XCTAssertEqual(marking(editor.container), expected, pasted ?? "cut")
            view.undoManager?.undo()
            XCTAssertEqual(view.string, "- a\n- b\n- c")
        }
    }

    func testMovingLinesByDraggingIsLeftToTheTextSystem() {
        let editor = editor("- a\n- b\n- c^")
        let view = editor.container.textView
        let lines = NSRange(location: 6, length: 2)
        view.setSelectedRange(lines)
        view.isPerformingDrop = true
        XCTAssertTrue(view.shouldChangeText(in: lines, replacementString: ""))
        view.isPerformingDrop = false
        XCTAssertFalse(view.shouldChangeText(in: lines, replacementString: ""))
    }

    func testUndoBringsJoinedLinesBackInOneStep() {
        let source = "1. a\n2. b\n   - c\n3. d"
        let editor = editor("1. a^\n2. b\n   - c\n3. d")
        perform(#selector(NSResponder.deleteForward(_:)), in: editor)
        XCTAssertEqual(marking(editor.container), "1. a^b\n   - c\n2. d")
        editor.container.textView.undoManager?.undo()
        XCTAssertEqual(editor.container.textView.string, source)
    }

    func testUndoBringsTheFormattedWordBackInOneStep() {
        let editor = editor("Some **bold^** word.")
        perform(Self.wordBack, in: editor)
        editor.container.textView.undoManager?.undo()
        XCTAssertEqual(editor.container.textView.string, "Some **bold** word.")
        editor.container.textView.undoManager?.redo()
        XCTAssertEqual(editor.container.textView.string, "Some  word.")
    }

    func testSourceCodeModeDeletesTheCharactersItShows() {
        let editor = editor("Some **bold^** word.")
        editor.container.sourceCodeMode = true
        perform(Self.wordBack, in: editor)
        XCTAssertEqual(marking(editor.container), "Some **^** word.")
    }

    private typealias Editor = (
        container: MarkdownTextViewContainer,
        coordinator: MarkdownEditorCoordinator,
        window: NSWindow
    )

    private func assertDeletions(
        _ command: Selector, _ cases: [(before: String, after: String)], line: UInt = #line
    ) {
        for (before, after) in cases {
            let editor = editor(before)
            perform(command, in: editor)
            XCTAssertEqual(marking(editor.container), after, "\(command) at \(before)", line: line)
        }
    }

    private func editor(_ marked: String) -> Editor {
        let caret = (marked as NSString).range(of: "^").location
        let source = marked.replacingOccurrences(of: "^", with: "")
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        // Never on screen. The window gives the text view its undo manager.
        let window = NSWindow(contentRect: container.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = container
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        container.textView.delegate = coordinator
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        return (container, coordinator, window)
    }

    private func perform(_ command: Selector, in editor: Editor) {
        let textView = editor.container.textView
        if textView.delegate?.textView?(textView, doCommandBy: command) != true { textView.perform(command, with: nil) }
        editor.container.applyMarkdownRendering(preservingSelection: true)
    }

    private func marking(_ container: MarkdownTextViewContainer) -> String {
        (container.textView.string as NSString).replacingCharacters(in: container.textView.selectedRange(), with: "^")
    }
}
