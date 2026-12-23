import AppKit
import MarkdownExport
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Temporary: the time of a keystroke in the middle of long documents. Never committed.
@MainActor
final class TypeSpeedTests: XCTestCase {
    func testKeystroke() throws {
        guard ProcessInfo.processInfo.environment["TYPE_SPEED"] != nil else { return }
        for (name, line, header) in [
            ("paragraphs", "Some words in a line\n\n", ""), ("quote", "> Some words in a line\n", ""),
            ("callout", "> Some words in a line\n", "> [!NOTE]\n"), ("quoted list", "> - Some words in a line\n", ""),
            ("indented", "    \"name\": \"value\",\n", "{\n"), ("list", "- Some words in a line\n", "")
        ] {
            for count in [300, 3000, 10000] {
                let source = header + String(repeating: line, count: count) + "\nEnd"
                let editor = makeMarkdownTextViewFocusedEditor()
                editor.container.updateText(source)
                editor.container.applyMarkdownRendering(preservingSelection: true)
                let view = editor.container.textView
                let middle = (source as NSString).range(
                    of: "me", range: NSRange(location: source.utf16.count / 2, length: 200)
                ).location
                view.setSelectedRange(NSRange(location: middle, length: 0))
                editor.container.applyMarkdownRendering(preservingSelection: true)
                var times: [Double] = []
                for _ in 0..<7 {
                    let begin = Date()
                    view.insertText("x", replacementRange: view.selectedRange())
                    editor.container.applyMarkdownRendering(preservingSelection: true)
                    times.append(Date().timeIntervalSince(begin) * 1000)
                }
                print("SPEED", name, count, String(format: "%.1f ms", times.sorted()[3]))
            }
        }
    }

    func testExport() throws {
        guard let folder = ProcessInfo.processInfo.environment["TYPE_EXPORT"] else { return }
        for name in ["doc", "more", "callout"] {
            let text = try String(contentsOfFile: "\(folder)/\(name).md", encoding: .utf8)
            try MarkdownHTMLExporter.htmlDocument(from: text, title: name)
                .write(toFile: "\(folder)/\(name).html", atomically: true, encoding: .utf8)
        }
    }
}
