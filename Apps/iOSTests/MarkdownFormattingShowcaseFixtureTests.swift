import MarkdownCore
import XCTest
@testable import HiMarkdowniOS

/// The formatting showcase document exercised through the iOS editor: source
/// fidelity through a full render, and the windowed selection apply against
/// a fresh full render at probes across every construct family.
@MainActor
final class MarkdownFormattingShowcaseFixtureTests: XCTestCase {
    private func fixture() throws -> String {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "formatting-showcase-demo", withExtension: "md"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testRenderPreservesSourceFidelity() throws {
        let source = try fixture()
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        XCTAssertEqual(controller.textView.textStorage.string, source)
    }

    func testWindowedCaretMovesMatchFullRendersAcrossTheDocument() throws {
        let source = try fixture()
        let controller = MarkdownEditorController()
        controller.textViewDidBeginEditing(controller.textView)
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        controller.source = source
        controller.textView.layoutIfNeeded()

        let ns = source as NSString
        for caret in stride(from: 0, through: ns.length, by: 211) {
            controller.textView.selectedRange = NSRange(location: caret, length: 0)
            controller.applyRendering(preservingSelection: true)

            let reference = fullRenderReference(
                for: source,
                frame: controller.textView.frame,
                selection: controller.textView.selectedRange
            )

            let a = controller.textView.textStorage
            let b = reference.textView.textStorage
            XCTAssertEqual(a.string, b.string)
            var index = 0
            while index < a.length {
                var rangeA = NSRange(); var rangeB = NSRange()
                let attrsA = a.attributes(at: index, effectiveRange: &rangeA)
                let attrsB = b.attributes(at: index, effectiveRange: &rangeB)
                XCTAssertEqual(
                    Set(attrsA.keys.map(\.rawValue)),
                    Set(attrsB.keys.map(\.rawValue)),
                    "attribute keys diverge at \(index), caret \(caret)"
                )
                let fa = (attrsA[.font] as? UIFont)?.pointSize
                let fb = (attrsB[.font] as? UIFont)?.pointSize
                XCTAssertEqual(fa, fb, "font size diverges at \(index), caret \(caret)")
                if Set(attrsA.keys.map(\.rawValue)) != Set(attrsB.keys.map(\.rawValue)) { return }
                index = max(index + 1, min(NSMaxRange(rangeA), NSMaxRange(rangeB)))
            }
        }
    }
}
