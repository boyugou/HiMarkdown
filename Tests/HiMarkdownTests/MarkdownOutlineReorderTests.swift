import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownOutlineReorderTests: XCTestCase {
    private func location(of title: String, in text: String) -> Int {
        MarkdownOutline.items(for: text).first { $0.title == title }!.sourceRange.location
    }

    private func moved(_ text: String, _ title: String, _ move: MarkdownSectionMove) -> (String, Int)? {
        guard let edit = MarkdownOutlineReorder.edit(
            in: text,
            headingAt: location(of: title, in: text),
            move: move
        ) else { return nil }
        let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        return (result, edit.movedHeadingLocation)
    }

    func testMoveSectionDownSwapsWithNextSibling() {
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n\n# C\n\nccc\n"
        let (result, caret) = moved(doc, "B", .down)!
        XCTAssertEqual(result, "# A\n\naaa\n\n# C\n\nccc\n\n# B\n\nbbb\n")
        XCTAssertEqual((result as NSString).substring(from: caret).hasPrefix("# B"), true)
    }

    func testMoveSectionUpSwapsWithPreviousSibling() {
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n\n# C\n\nccc\n"
        let (result, caret) = moved(doc, "B", .up)!
        XCTAssertEqual(result, "# B\n\nbbb\n\n# A\n\naaa\n\n# C\n\nccc\n")
        XCTAssertEqual(caret, 0)
    }

    func testMoveSectionKeepsCRLFAtJunction() {
        let doc = "# A\r\n\r\naaa\r\n\r\n# B\r\n\r\nbbb\r\n"
        let (result, _) = moved(doc, "B", .up)!
        // The swap must not splice a bare LF into a CRLF document: every LF in
        // the result must be preceded by CR (no mixed line endings).
        let ns = result as NSString
        for i in 0..<ns.length where ns.character(at: i) == 10 {
            XCTAssertTrue(i > 0 && ns.character(at: i - 1) == 13, "lone LF at offset \(i) — junction spliced bare \\n")
        }
        XCTAssertTrue(result.hasPrefix("# B"))
    }

    func testMoveCarriesEntireSubtree() {
        let doc = "# A\n\n## A1\n\nx\n\n## A2\n\ny\n\n# B\n\nz\n"
        let (result, _) = moved(doc, "A", .down)!
        XCTAssertEqual(result, "# B\n\nz\n\n# A\n\n## A1\n\nx\n\n## A2\n\ny\n")
    }

    func testMoveChildSiblingStaysWithinParent() {
        let doc = "# A\n\n## A1\n\nx\n\n## A2\n\ny\n\n# B\n\nz\n"
        let (result, _) = moved(doc, "A1", .down)!
        XCTAssertEqual(result, "# A\n\n## A2\n\ny\n\n## A1\n\nx\n\n# B\n\nz\n")
    }

    func testSelectionFollowsTheOtherSectionThroughASetextSwap() throws {
        let doc = "Alpha\r\n=====\r\n\r\nField 👩‍🔬 notes.\r\n\r\nBeta\r\n====\r\n\r\nOther note."
        let selected = (doc as NSString).range(of: "👩‍🔬 notes")
        let edit = try XCTUnwrap(MarkdownOutlineReorder.edit(
            in: doc, headingAt: location(of: "Beta", in: doc), move: .up, selection: selected
        ))
        let updated = (doc as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(edit.selectedRangeAfterEdit, (updated as NSString).range(of: "👩‍🔬 notes"))
        XCTAssertTrue(updated.hasPrefix("Beta\r\n====\r\n"))
    }

    func testCaretAtEndOfFinalBodyFollowsItsText() throws {
        let doc = "# A\n\nfirst\n\n# B\n\nlast"
        let caret = NSRange(location: doc.utf16.count, length: 0)
        let edit = try XCTUnwrap(MarkdownOutlineReorder.edit(
            in: doc, headingAt: location(of: "B", in: doc), move: .up, selection: caret
        ))
        let updated = (doc as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(
            edit.selectedRangeAfterEdit,
            NSRange(location: NSMaxRange((updated as NSString).range(of: "last")), length: 0)
        )
    }

    func testPartialSelectionAcrossSiblingsCollapsesAtItsMappedStart() throws {
        let doc = "# A\n\nstart\n\n# B\n\nend\n\n# C\n\nappendix"
        let source = doc as NSString
        let from = source.range(of: "start").location
        let to = NSMaxRange(source.range(of: "end"))
        let edit = try XCTUnwrap(MarkdownOutlineReorder.edit(
            in: doc, headingAt: location(of: "B", in: doc), move: .up,
            selection: NSRange(location: from, length: to - from)
        ))
        let updated = source.replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(
            edit.selectedRangeAfterEdit,
            NSRange(location: (updated as NSString).range(of: "start").location, length: 0)
        )
    }

    func testOutlineRequestRejectsAStaleHeadingAtAnOtherwiseValidOffset() throws {
        let old = "# A\n\nfirst\n\n# B\n\nlast"
        let expected = try XCTUnwrap(MarkdownOutline.items(for: old).first)
        let changed = "# C\n\nfirst\n\n# B\n\nlast"
        XCTAssertNil(MarkdownOutlineReorder.edit(
            in: changed, headingAt: expected.sourceRange.location, move: .down, expectedHeading: expected
        ))
    }

    func testMoveAvailabilityIsComputedFromExistingOutlineItems() {
        let doc = "# A\n\n## A1\n\nx\n\n## A2\n\ny\n\n# B\n\nz\n"
        let items = MarkdownOutline.items(for: doc)
        let availability = MarkdownOutlineReorder.moveAvailability(for: items)

        func value(_ title: String) -> MarkdownOutlineMoveAvailability {
            let item = items.first { $0.title == title }!
            return availability[item.id]!
        }

        XCTAssertEqual(value("A"), MarkdownOutlineMoveAvailability(canMoveUp: false, canMoveDown: true))
        XCTAssertEqual(value("A1"), MarkdownOutlineMoveAvailability(canMoveUp: false, canMoveDown: true))
        XCTAssertEqual(value("A2"), MarkdownOutlineMoveAvailability(canMoveUp: true, canMoveDown: false))
        XCTAssertEqual(value("B"), MarkdownOutlineMoveAvailability(canMoveUp: true, canMoveDown: false))
    }

    func testCannotMoveFirstSiblingUp() {
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n"
        XCTAssertNil(MarkdownOutlineReorder.edit(in: doc, headingAt: location(of: "A", in: doc), move: .up))
    }

    func testCannotMoveLastSiblingDown() {
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n"
        XCTAssertNil(MarkdownOutlineReorder.edit(in: doc, headingAt: location(of: "B", in: doc), move: .down))
    }

    func testLastChildCannotMoveDownPastParentBoundary() {
        let doc = "# A\n\n## A1\n\nx\n\n## A2\n\ny\n\n# B\n\nz\n"
        XCTAssertNil(MarkdownOutlineReorder.edit(in: doc, headingAt: location(of: "A2", in: doc), move: .down))
    }

    func testNonHeadingLocationReturnsNil() {
        let doc = "# A\n\naaa\n"
        XCTAssertNil(MarkdownOutlineReorder.edit(in: doc, headingAt: 5, move: .down))
    }

    func testSetextHeadingSectionCarriesItsUnderline() {
        let doc = "Alpha\n=====\n\naaa\n\nBeta\n====\n\nbbb\n"
        let (result, _) = moved(doc, "Alpha", .down)!
        XCTAssertEqual(result, "Beta\n====\n\nbbb\n\nAlpha\n=====\n\naaa\n")
    }

    func testSetextParentCarriesAtxChildSubtree() {
        let doc = "One\n===\n\n## Sub\n\nx\n\nTwo\n===\n\ny\n"
        let (result, _) = moved(doc, "One", .down)!
        XCTAssertEqual(result, "Two\n===\n\ny\n\nOne\n===\n\n## Sub\n\nx\n")
    }

    func testNormalizesJunctionSpacingToOneBlankLine() {
        // The last section has only a single trailing newline; after moving it
        // up, the junction with its new neighbor still gets one blank line.
        let doc = "# A\n\naaa\n\n# B\n\nbbb"
        let (result, _) = moved(doc, "B", .up)!
        XCTAssertEqual(result, "# B\n\nbbb\n\n# A\n\naaa")
    }
}
