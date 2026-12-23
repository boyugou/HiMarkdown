import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownCore
@testable import MarkdownRender

extension NSAttributedString {
    /// The number that is drawn in place of the footnote label here.
    func footnoteNumber(at location: Int) -> String? {
        let glyph = attribute(.hiMarkdownInlineImageGlyph, at: location, effectiveRange: nil)
        guard case .text(let number)? = (glyph as? MarkdownInlineImageGlyph)?.artwork else { return nil }
        return number.string
    }
}

/// A note and the references to it show one number on the page.
@MainActor
final class MarkdownFootnoteRenderingTests: XCTestCase {
    private let source = """
    The first[^b] and the second[^a][^b], and nothing[^x].

    [^a]: Written first.
    [^b]: Written second.
    [^c]: Nothing refers to this.
    """

    private func render(_ source: String, caret: Int? = nil) -> NSAttributedString {
        MarkdownAttributeRenderer().render(
            source, width: 800, activeRanges: caret.map { [NSRange(location: $0, length: 0)] } ?? []
        )
    }

    /// The drawn numbers in the order of the text, with the source that each one covers.
    private func numbers(in text: NSAttributedString) -> [String] {
        var found: [String] = []
        text.enumerateAttribute(.hiMarkdownInlineImageGlyph, in: NSRange(
            location: 0,
            length: text.length
        )) { value, range, _ in
            guard let glyph = value as? MarkdownInlineImageGlyph, case .text(let number) = glyph.artwork else { return }
            let label = (text.string as NSString).substring(from: range.location).prefix { $0 != "]" }
            found.append("\(number.string) \(label)]")
        }
        return found
    }

    func testReferencesAndNotesShowTheSameNumbers() {
        XCTAssertEqual(
            numbers(in: render(source)), ["1 [^b]", "2 [^a]", "1 [^b]", "2 [^a]", "1 [^b]"]
        )
    }

    func testTheCaretShowsTheLabelItIsIn() throws {
        let text = source as NSString
        let reference = text.range(of: "[^b]"), note = text.range(of: "[^b]:")
        XCTAssertEqual(numbers(in: render(source, caret: reference.location + 2)).count, 4)
        XCTAssertEqual(numbers(in: render(source, caret: note.location + 2)).count, 4)
        // Typing in the text of a note does not move it.
        XCTAssertEqual(numbers(in: render(source, caret: NSMaxRange(note) + 1)).count, 5)
        XCTAssertEqual(numbers(in: render(source, caret: NSMaxRange(note) + 4)).count, 5)
    }

    func testALabelWithoutANumberStaysReadable() throws {
        let rendered = render(source + "\n[^a]: The second of this name.\n")
        let text = rendered.string as NSString
        for place in [text.range(of: "[^c]"), text.range(of: "[^a]", options: .backwards)] {
            let font = try XCTUnwrap(rendered.attribute(.font, at: place.location + 2, effectiveRange: nil) as? NSFont)
            XCTAssertGreaterThan(font.pointSize, 10)
        }
        XCTAssertEqual(numbers(in: rendered).count, 5)
    }

    func testEveryLineOfANoteStartsInOneColumn() throws {
        let long = String(repeating: "A long note that needs a second line. ", count: 6)
        let source = "Text[^note].\n\n[^note]: \(long)\n    More of it."
        let host = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 600, height: 500))
        host.container.updateText(source)
        host.container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let view = host.container.textView
        let layout = try XCTUnwrap(view.layoutManager), container = try XCTUnwrap(view.textContainer)
        layout.ensureLayout(for: container)
        func left(of character: Int) -> CGFloat {
            layout.boundingRect(
                forGlyphRange: layout.glyphRange(
                    forCharacterRange: NSRange(location: character, length: 1), actualCharacterRange: nil
                ), in: container
            ).minX
        }
        let start = (source as NSString).range(of: "A long").location
        let first = layout.glyphIndexForCharacter(at: start)
        var line = NSRange()
        layout.lineFragmentRect(forGlyphAt: first, effectiveRange: &line)
        let second = layout.characterIndexForGlyph(at: NSMaxRange(line))
        let more = (source as NSString).range(of: "More").location
        XCTAssertEqual(left(of: second), left(of: start), accuracy: 0.6)
        XCTAssertEqual(left(of: more), left(of: start), accuracy: 0.6)
        XCTAssertGreaterThan(left(of: start), left(of: 0) + 15)
    }

    /// A line with a number once was higher than the others, with the number far above the words.
    func testANumberLeavesTheLineAsHighAsTheOthers() throws {
        let words = String(repeating: "Some words of a long paragraph. ", count: 12)
        let source = "\(words)One[^a] more.\n\n[^a]: Note.\n"
        let host = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 600, height: 500))
        host.container.updateText(source)
        let view = host.container.textView
        view.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let layout = try XCTUnwrap(view.layoutManager), container = try XCTUnwrap(view.textContainer)
        layout.ensureLayout(for: container)
        let first = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let place = (source as NSString).range(of: "[^a]").location
        let last = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: place), effectiveRange: nil)
        XCTAssertGreaterThan(last.minY, first.maxY - 1)
        XCTAssertEqual(last.height, first.height, accuracy: 0.6)
        XCTAssertNil(view.textStorage?.attribute(.baselineOffset, at: place, effectiveRange: nil))
    }

    func testANoteIsNotShownAsCodeInItsSecondLine() {
        let source = "Body[^a].\n\n[^a]: First line of the note\n    continued body line\n"
        let rendered = render(source)
        let line = (source as NSString).range(of: "continued body").location
        XCTAssertNil(rendered.attribute(.hiMarkdownCodeBlock, at: line, effectiveRange: nil))
        XCTAssertEqual(rendered.string, source)
    }

    func testTwoNumbersOfOneWordStandApart() throws {
        func width(_ source: String) throws -> CGFloat {
            let rendered = render(source)
            let kern = rendered.attribute(.kern, at: 4, effectiveRange: nil) as? CGFloat
            return try XCTUnwrap(kern)
        }
        let notes = "\n\n[^a]: A.\n[^b]: B.\n"
        XCTAssertGreaterThan(try width("Text[^a][^b]." + notes), try width("Text[^a], [^b]." + notes) + 2)
    }

    /// The new reference is far from the notes, and all of their numbers change.
    func testANewReferenceChangesTheNumbersEverywhere() throws {
        let filler = String(repeating: "A paragraph.\n\n", count: 30)
        let source = "Start.\n\n\(filler)One[^a], two[^b].\n\n| A |\n| --- |\n| Cell[^b] |\n\n[^a]: A.\n[^b]: B.\n[^c]: C.\n"
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.updateText(source)
        let view = host.container.textView
        view.setSelectedRange(NSRange(location: 5, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        view.insertText("[^b]", replacementRange: NSRange(location: 5, length: 0))
        view.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let shown = numbers(in: try XCTUnwrap(view.textStorage))
        XCTAssertEqual(shown, ["1 [^b]", "2 [^a]", "1 [^b]", "2 [^a]", "1 [^b]"])
        view.insertText("", replacementRange: NSRange(location: 5, length: 4))
        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(
            numbers(in: try XCTUnwrap(view.textStorage)), ["1 [^a]", "2 [^b]", "1 [^a]", "2 [^b]"]
        )
    }

    /// Of several notes with one label, the first has the number. Nothing else in the
    /// document changes when an edit makes another one the first.
    func testTheNumberGoesToTheNoteThatBecomesTheFirst() throws {
        let filler = String(repeating: "A paragraph.\n\n", count: 30)
        let source = "Start.\n\n\(filler)One[^a].\n\n[^a]: Same.\n\n\(filler)[^a]: Same.\n\n\(filler)[^a]: Same.\n"
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.updateText(source)
        let view = host.container.textView
        func numbered() throws -> [Int] {
            let storage = try XCTUnwrap(view.textStorage), text = storage.string as NSString
            var notes: [Int] = [], start = 0
            while true {
                let found = text.range(of: "[^a]: ", range: NSRange(location: start, length: text.length - start))
                guard found.location != NSNotFound else { return notes }
                notes.append(storage.footnoteNumber(at: found.location) == nil ? 0 : 1)
                start = NSMaxRange(found)
            }
        }
        func replace(_ range: NSRange, with text: String) {
            view.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
            view.insertText(text, replacementRange: range)
            view.setSelectedRange(NSRange(location: 0, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
        }
        replace(NSRange(location: 5, length: 0), with: "")
        XCTAssertEqual(try numbered(), [1, 0, 0])
        replace(NSRange(location: 8, length: 0), with: "[^a]: Same.\n\n")
        XCTAssertEqual(try numbered(), [1, 0, 0, 0])
        replace(NSRange(location: 8, length: 13), with: "")
        XCTAssertEqual(try numbered(), [1, 0, 0])
        replace((view.string as NSString).range(of: "[^a]: "), with: "")
        XCTAssertEqual(try numbered(), [1, 0])
    }

    func testATableCellShowsTheNumber() throws {
        let source = "One[^long].\n\n| Name |\n| --- |\n| Cell[^note] |\n\n[^note]: N.\n[^long]: L.\n"
        var renderer = MarkdownAttributeRenderer()
        renderer.footnotes = MarkdownFootnotes(in: renderer.parse(source))
        XCTAssertEqual(renderer.styledTableCell("Cell[^note]", isHeader: false).string, "Cell2")
        XCTAssertEqual(renderer.styledTableCell("Cell[^none]", isHeader: false).string, "Cell[^none]")
        XCTAssertEqual(
            renderer.styledTableCell("Cell[^note]", isHeader: false).size().height,
            renderer.styledTableCell("Cell", isHeader: false).size().height, accuracy: 0.5
        )
    }
}
