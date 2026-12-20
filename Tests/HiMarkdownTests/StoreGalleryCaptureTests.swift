import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class StoreGalleryCaptureTests: XCTestCase {
    func testCaptureTableEditingForTheStore() async throws {
        guard let output = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_STORE_GALLERY"] else { return }
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.setContentSize(NSSize(width: 980, height: 540))
        host.container.scrollView.scrollerStyle = .overlay
        host.container.layoutSubtreeIfNeeded()
        host.container.renderSettings = EditorRenderSettings(
            bodyFontSize: 27, lineHeightMultiple: 1.2, palette: ThemePalette(theme: .daylight)
        )

        let source = """
        # Tidepool notebook

        ## Along the waterline

        | Pool | What we found | Count |
        | --- | --- | ---: |
        | North shelf | Green anemones | 4 |
        | Sand channel | Hermit crabs | 7 |
        | Outer ledge | Mussels | 11 |

        ## Next visit

        - [x] Label the sketches.
        - [ ] Bring the tide chart.
        """
        let view = host.container.textView
        host.container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(view.textStorage)
        let table = try XCTUnwrap((0..<storage.length).first {
            storage.attribute(.hiMarkdownBlockImageGlyph, at: $0, effectiveRange: nil) != nil
        })
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: table, displayRow: 2, displayColumn: 1))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText(
            "Hermit crabs in shallows",
            replacementRange: NSRange(location: 0, length: editor.string.utf16.count)
        )
        XCTAssertEqual(view.string, source)
        host.container.layoutSubtreeIfNeeded()
        let rect = view.visibleRect
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        let file = URL(fileURLWithPath: output, isDirectory: true).appendingPathComponent("mac-table-editing.png")
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file, options: .atomic)
    }
}
