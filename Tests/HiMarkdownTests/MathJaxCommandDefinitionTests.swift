import AppKit
import MarkdownCore
import MarkdownExport
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A formula can define a command, such as with `\newcommand`, for the other
/// formulas of its document.
@MainActor
final class MathJaxCommandDefinitionTests: XCTestCase {
    private func render(_ source: String) -> NSAttributedString {
        MarkdownAttributeRenderer().render(source, width: 600, activeRanges: [])
    }

    /// The sizes of the drawn formulas and tables, in source order. The tests
    /// use commands whose meanings differ in size.
    private func sizes(_ text: NSAttributedString) -> [CGSize] {
        var result: [CGSize] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            if let glyph = attributes[.hiMarkdownInlineImageGlyph] as? MarkdownInlineImageGlyph {
                result.append(glyph.drawSize)
            } else if let glyph = attributes[.hiMarkdownBlockImageGlyph] as? MarkdownBlockImageGlyph {
                result.append(glyph.drawSize)
            }
        }
        return result
    }

    private func inlineSize(_ latex: String) throws -> CGSize {
        try XCTUnwrap(sizes(render("See $\(latex)$ here.")).first)
    }

    /// An editor that records each edit, so that it renders only what changed.
    private func editor() -> (container: MarkdownTextViewContainer, coordinator: MarkdownEditorCoordinator) {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        container.textView.delegate = coordinator
        return (container, coordinator)
    }

    func testFormulasInALongDocumentCanUseCommandsDefinedInIt() throws {
        let uses = (1...200).map { "Here $\\hmTestSet_{\($0)}$ is used." }
        let source = "$$\n\\newcommand{\\hmTestSet}{\\mathbb{Q}} \\hmTestSet\n$$\n\n" + uses.joined(separator: "\n\n")
        let drawn = sizes(render(source))
        XCTAssertEqual(drawn.count, 201)
        for number in [1, 2, 3, 4, 150, 200] {
            XCTAssertEqual(drawn[number], try inlineSize("\\mathbb{Q}_{\(number)}"))
        }
    }

    func testTwoDocumentsCanDefineTheSameCommandDifferently() throws {
        let first = "$\\newcommand{\\hmShared}{x}$\n\nSee $\\hmShared$ here."
        let second = "$\\newcommand{\\hmShared}{x+y+z}$\n\nSee $\\hmShared$ here."
        XCTAssertEqual(sizes(render(first)).last, try inlineSize("x"))
        XCTAssertEqual(sizes(render(second)).last, try inlineSize("x+y+z"))
        XCTAssertEqual(sizes(render(first)).last, try inlineSize("x"))
    }

    func testADefinitionDoesNotReachAnotherDocument() throws {
        let vector = try inlineSize("\\vec{x}")
        let source = "$\\renewcommand{\\vec}[1]{\\frac{#1}{2}}$\n\nSee $\\vec{x}$ here."
        XCTAssertEqual(sizes(render(source)).last, try inlineSize("\\frac{x}{2}"))
        XCTAssertEqual(try inlineSize("\\vec{x}"), vector)
        // The same formula, written so that it was not drawn before.
        XCTAssertEqual(try inlineSize("\\vec {x}"), vector)
    }

    func testAFormulaBeforeItsDefinitionIsDrawn() throws {
        let source = "See $\\hmLater$ here.\n\n$\\newcommand{\\hmLater}{x+y+z}$"
        XCTAssertEqual(sizes(render(source)).first, try inlineSize("x+y+z"))
    }

    func testEachFormulaUsesTheDefinitionBeforeIt() throws {
        let source = """
        $\\newcommand{\\hmAgain}{x}$

        See $\\hmAgain$ here.

        $\\renewcommand{\\hmAgain}{x+y+z}$

        See $\\hmAgain$ here.
        """
        for _ in 0..<2 {
            let drawn = sizes(render(source))
            XCTAssertEqual(drawn.count, 4)
            XCTAssertEqual(drawn[1], try inlineSize("x"))
            XCTAssertEqual(drawn[3], try inlineSize("x+y+z"))
        }
    }

    func testTablesAndBlocksUseTheDefinitionsOfTheirDocument() throws {
        func table(_ latex: String) -> String { "| A |\n| --- |\n| $\(latex)$ |" }
        func block(_ latex: String) -> String { "$$\n\(latex)\n$$" }
        func fence(_ latex: String) -> String { "```math\n\(latex)\n```" }
        for body in ["\\frac{\\frac{1}{2}}{\\frac{3}{4}}", "x"] {
            let definition = "$\\newcommand{\\hmCell}{\(body)}$\n\n"
            for make in [table, block, fence] {
                XCTAssertEqual(
                    try XCTUnwrap(sizes(render(definition + make("\\hmCell"))).last),
                    try XCTUnwrap(sizes(render(definition + make(body))).last),
                    make(body)
                )
            }
        }
    }

    func testExportUsesTheDefinitionBeforeEachFormula() throws {
        let source = """
        $\\newcommand{\\hmExport}{x}$

        See $\\hmExport$ here.

        $\\renewcommand{\\hmExport}{x+y+z}$

        See $\\hmExport$ here.
        """
        let options = MarkdownSyntaxOptions.default
        func export(_ source: String) -> [String] {
            let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "Test", syntaxOptions: options)
            let filled = MarkdownExportMathPreRenderer.substitutingMath(
                in: html,
                source: source,
                syntaxOptions: options
            )
            return filled.components(separatedBy: "\n").filter { $0.contains("See ") }.map {
                $0.replacingOccurrences(of: #" data-[a-z-]+="[^"]*""#, with: "", options: .regularExpression)
            }
        }
        let used = export(source)
        XCTAssertEqual(used.count, 2)
        XCTAssertEqual(used.first, export("See $x$ here.").first)
        XCTAssertEqual(used.last, export("See $x+y+z$ here.").first)
    }

    func testEditingADefinitionRedrawsTheFormulasThatUseIt() throws {
        let filler = String(repeating: "A paragraph of text.\n\n", count: 400)
        let (container, coordinator) = editor()
        defer { withExtendedLifetime(coordinator) {} }
        for definition in ["$\\newcommand{\\hmEdit}{x}$", "$$\n\\newcommand{\\hmEdit}{x}\n$$"] {
            container.updateText("\(definition)\n\n\(filler)See $\\hmEdit$ here.")
            let storage = try XCTUnwrap(container.textView.textStorage)
            XCTAssertEqual(sizes(storage).last, try inlineSize("x"))

            let body = (container.textView.string as NSString).range(of: "{x}")
            container.textView.setSelectedRange(NSRange(location: body.location + 2, length: 0))
            container.textView.insertText("+y+z", replacementRange: container.textView.selectedRange())
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(sizes(storage).last, try inlineSize("x+y+z"), definition)
        }
    }

    func testEditedDocumentsShowTheSameFormulasAsOpenedOnes() throws {
        var random = SeededGenerator(state: 7)
        func number() -> String { String(Int.random(in: 1...99999, using: &random)) }
        func line() -> String {
            switch Int.random(in: 0..<5, using: &random) {
            case 0: "First $\\renewcommand{\\hmFuzz}{(\(number()))}$ here."
            case 1: "First $\\def\\hmOther{(\(number()) + \\hmFuzz)}$ here."
            case 2: "Plain text (\(number()))."
            default: "See $\\hmFuzz + (\(number()))$ and $\\hmOther$ here."
            }
        }
        // Between the lines that change, formulas of the other kinds stay.
        let fixed = ["| A |\n| --- |\n| $\\hmFuzz$ |", "$$\n\\hmFuzz\n$$", "> | A |\n> | --- |\n> | $\\hmOther$ |"]
        var paragraphs: [String] = []
        for group in 0..<10 { paragraphs += [line(), line(), fixed[group % 3]] }
        let (edited, coordinator) = editor()
        let (opened, _) = editor()
        defer { withExtendedLifetime(coordinator) {} }
        func show(_ container: MarkdownTextViewContainer) throws -> [CGSize] {
            container.textView.setSelectedRange(NSRange(location: 0, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            return sizes(try XCTUnwrap(container.textView.textStorage))
        }
        edited.updateText("Start\n\n" + paragraphs.joined(separator: "\n\n") + "\n\nEnd")
        for step in 0..<60 {
            let index = Int.random(in: 0..<10, using: &random) * 3 + Int.random(in: 0..<2, using: &random)
            let start = 7 + paragraphs[..<index].reduce(0) { $0 + $1.utf16.count + 2 }
            let old = paragraphs[index] as NSString
            // Mostly a new number, which leaves every delimiter in place.
            let changesLine = step % 6 == 5
            let range = changesLine
                ? NSRange(location: 0, length: old.length)
                : old.range(of: "[0-9]+", options: .regularExpression)
            let new = changesLine ? line() : number()
            paragraphs[index] = old.replacingCharacters(in: range, with: new)
            edited.textView.insertText(
                new,
                replacementRange: NSRange(location: start + range.location, length: range.length)
            )
            let shown = try show(edited)
            opened.updateText("Start\n\n" + paragraphs.joined(separator: "\n\n") + "\n\nEnd")
            XCTAssertEqual(edited.textView.string, opened.textView.string)
            XCTAssertEqual(shown, try show(opened), "step \(step)")
        }
        XCTAssertGreaterThan(edited.parseStatistics.incrementalParses, 40, "the edits have to be partial renders")
    }

    func testReadsTheNamesThatAFormulaDefines() {
        let cases: [(String, Set<String>)] = [
            ("\\newcommand{\\R}{\\mathbb{R}}", ["\\R"]),
            ("\\newcommand*{\\norm}[1]{\\|#1\\|} \\def\\e{e}", ["\\norm", "\\e"]),
            ("\\renewcommand\\vec[1]{#1}", ["\\vec"]),
            ("\\DeclareMathOperator*{\\argmax}{arg\\,max}", ["\\argmax"]),
            ("\\DeclarePairedDelimiter\\abs{|}{|}", ["\\abs"]),
            ("\\let \\old \\vec", ["\\old"]),
            ("\\newenvironment{cases*}{a}{b}", ["{cases*}", "\\cases*"]),
            ("a \\newline b \\left( c \\right) \\deg \\leq", []),
            ("\\def", ["{}", "\\"]),
            ("x \\", [])
        ]
        for (latex, names) in cases {
            XCTAssertEqual(MathDefinitions.namesDefined(in: latex), names, latex)
        }
    }

    func testOnlyFormulasThatUseADefinitionCarryIt() {
        func definitions(_ source: String) -> MathDefinitions { MathDefinitions(in: MarkdownParser().parse(source)) }
        let one = "\\newcommand{\\hmA}{a}"
        let two = "\\newcommand{\\hmB}{b}"
        let document = definitions("$\(one)$ and $\(two)$")
        XCTAssertEqual(document.formulas(for: "\\hmA", at: 90), [one, two])
        XCTAssertEqual(document.formulas(for: "x + \\hmAlpha", at: 90), [])
        XCTAssertEqual(document.formulas(for: "\\hmB", at: 25), [two, one])
        XCTAssertTrue(document.matches(definitions("Moved. $\(one)$\n\n$\(two)$ $x$")))
        XCTAssertFalse(document.matches(definitions("$\(two)$ and $\(one)$")))
        XCTAssertFalse(document.matches(.none))
    }
}
