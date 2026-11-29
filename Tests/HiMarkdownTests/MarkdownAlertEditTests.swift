import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownAlertEditTests: XCTestCase {
    private func apply(_ edit: MarkdownBlockEdit?, to text: String) -> String? {
        guard let edit else { return nil }
        let ns = text as NSString
        return ns.replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    func testWrapsPlainParagraphAsNoteAlert() {
        let text = "Heads up\n"
        let edit = MarkdownBlockEditor.alertEdit(kind: .note, text: text, selectedRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(apply(edit, to: text), "> [!NOTE]\n> Heads up\n")
    }

    func testWrapsMultilineSelection() {
        let text = "Line one\nLine two\n"
        let edit = MarkdownBlockEditor.alertEdit(kind: .warning, text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        XCTAssertEqual(apply(edit, to: text), "> [!WARNING]\n> Line one\n> Line two\n")
    }

    func testTogglesOffWhenAlreadySameKind() {
        let text = "> [!NOTE]\n> Heads up\n"
        let edit = MarkdownBlockEditor.alertEdit(kind: .note, text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        XCTAssertEqual(apply(edit, to: text), "Heads up\n")
    }

    func testSwitchesKindWhenDifferent() {
        let text = "> [!NOTE]\n> Heads up\n"
        let edit = MarkdownBlockEditor.alertEdit(kind: .tip, text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        XCTAssertEqual(apply(edit, to: text), "> [!TIP]\n> Heads up\n")
    }

    func testWrapsExistingBlockquoteWithoutDoublePrefix() {
        let text = "> quoted\n"
        let edit = MarkdownBlockEditor.alertEdit(kind: .important, text: text, selectedRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(apply(edit, to: text), "> [!IMPORTANT]\n> quoted\n")
    }

    func testRoundTripsWrapThenToggleOff() {
        let text = "Body text\n"
        let wrapped = apply(
            MarkdownBlockEditor.alertEdit(kind: .caution, text: text, selectedRange: NSRange(location: 0, length: 0)),
            to: text
        )!
        let unwrapped = apply(
            MarkdownBlockEditor.alertEdit(kind: .caution, text: wrapped, selectedRange: NSRange(location: 0, length: (wrapped as NSString).length)),
            to: wrapped
        )
        XCTAssertEqual(unwrapped, text)
    }

    func testWrappedAlertParsesBackAsAlertBlock() {
        let text = "Important info\n"
        let wrapped = apply(
            MarkdownBlockEditor.alertEdit(kind: .important, text: text, selectedRange: NSRange(location: 0, length: 0)),
            to: text
        )!
        let document = MarkdownParser().parse(wrapped)
        XCTAssertTrue(document.blocks.contains { $0.kind == .alert(kind: .important) })
    }

    func testReturnsNilForInvalidSelection() {
        XCTAssertNil(MarkdownBlockEditor.alertEdit(kind: .note, text: "abc", selectedRange: NSRange(location: 99, length: 0)))
    }
}

/// A caret anywhere inside an alert toggles the whole block — computing
/// from the caret's line alone duplicated the marker (body line) or left
/// the bodies quoted (marker line).
final class MarkdownAlertCaretToggleTests: XCTestCase {
    func testCaretOnABodyLineTogglesTheWholeAlertOff() throws {
        let text = "> [!NOTE]\n> Heads up\n"
        let caret = (text as NSString).range(of: "Heads").location
        let edit = try XCTUnwrap(MarkdownBlockEditor.alertEdit(
            kind: .note, text: text, selectedRange: NSRange(location: caret, length: 0)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(result, "Heads up\n")
    }

    func testCaretOnTheMarkerLineTogglesTheWholeAlertOff() throws {
        let text = "> [!NOTE]\n> Heads up\n"
        let edit = try XCTUnwrap(MarkdownBlockEditor.alertEdit(
            kind: .note, text: text, selectedRange: NSRange(location: 3, length: 0)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(result, "Heads up\n")
    }

    func testCaretOnABodyLineSwitchesKindOnTheMarker() throws {
        let text = "> [!NOTE]\n> Heads up\n"
        let caret = (text as NSString).range(of: "Heads").location
        let edit = try XCTUnwrap(MarkdownBlockEditor.alertEdit(
            kind: .warning, text: text, selectedRange: NSRange(location: caret, length: 0)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(result, "> [!WARNING]\n> Heads up\n")
    }
}

