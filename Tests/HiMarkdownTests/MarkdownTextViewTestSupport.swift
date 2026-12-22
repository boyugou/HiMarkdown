import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

struct MarkdownTextViewFocusedEditor {
    let container: MarkdownTextViewContainer
    let window: NSWindow
}

@MainActor
func makeMarkdownTextViewFocusedEditor(
    renderScheduler: RenderScheduler = RenderScheduler(),
    openURL: @escaping (URL) -> Void = { _ in }
) -> MarkdownTextViewFocusedEditor {
    let container = MarkdownTextViewContainer(openURL: openURL, renderScheduler: renderScheduler)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    window.contentView = container
    window.makeFirstResponder(container.textView)
    return MarkdownTextViewFocusedEditor(container: container, window: window)
}

func makeMarkdownTextViewTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

func makeMarkdownTextViewPNGImage(size: NSSize) throws -> Data {
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.systemBlue.setFill()
    NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
    image.unlockFocus()

    let tiff = try XCTUnwrap(image.tiffRepresentation)
    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
    return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
}

@MainActor
func markdownTextViewExpectedWritingContextMenuTitles() -> [String] {
    [
        ["Paragraph"],
        [""],
        AppCommandDefinition.inlineFormattingCommands
            .filter { $0.id != "clear-formatting" && $0.id != "toggle-comment" }
            .map(\.title),
        [""],
        AppCommandDefinition.blockFormattingCommands.map(\.title),
        [""],
        AppCommandDefinition.insertCommands.map(\.title),
        [""],
        ["Toggle Comment", "Clear Formatting"],
    ].flatMap { $0 }
}

final class MarkdownTextViewDenyingChangeDelegate: NSObject, NSTextViewDelegate {
    private let deniedRange: NSRange

    init(deniedRange: NSRange) {
        self.deniedRange = deniedRange
    }

    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        affectedCharRange != deniedRange
    }
}

extension NSRange {
    var upperBound: Int {
        location + length
    }
}

extension MarkdownTextViewFocusedEditor {
    /// What decides where an open table cell is on screen, for the message of a failed test.
    /// A resize lost the position once in CI, and not in hundreds of local runs.
    @MainActor
    var tableCellGeometry: String {
        let view = container.textView
        let scroll = container.scrollView
        return """
        clip \(scroll.contentView.bounds), text view \(view.frame.size), \
        cell \(String(describing: view.activeTableCellField?.frame)), \
        wrap width \(view.textContainer?.size.width ?? -1), overlay scrollers \(scroll.scrollerStyle == .overlay), \
        deferring \(container.isDeferringWidthTracking), \
        anchor \(String(describing: container.tableCellViewportAnchor?.viewportOffset))
        """
    }
}
