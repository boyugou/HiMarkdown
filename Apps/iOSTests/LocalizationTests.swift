import XCTest

/// Every bundled localization covers the full iOS key set — a missing key
/// would silently fall back to English for that language only.
final class LocalizationTests: XCTestCase {
    private let keys = [
        "Blockquote", "Body Text", "Bold", "Bulleted List", "Code", "Find",
        "Heading %d", "Inline Code", "Insert Link", "Couldn't export the document",
        "Couldn't open the document", "Couldn't save the document", "Export",
        "Find & Replace…", "Heading", "Hide Keyboard", "Italic", "Larger Text",
        "Link", "Numbered List", "OK", "Prefer Em Dashes", "Quote", "Redo",
        "Reset Text Size", "Share", "Share as HTML", "Share as PDF",
        "Smaller Text", "Strikethrough", "Task List", "Text Size",
        "Toggle Task Completion", "Undo", "Share as EPUB",
        // Link editor.
        "Edit Link", "Link address", "Remove Link", "Changes apply to this link only.", "Cancel", "Save",
        // Hardware-keyboard command titles.
        "Highlight", "Inline Math", "Increase Indent", "Decrease Indent",
        "Code Block", "Math Block", "Clear Formatting",
        "Thematic Break", "Toggle Comment",
        // Empty-document placeholder.
        "Start writing in Markdown…",
        "Your latest edits may not be persisted. Check iCloud or device storage.",
        // Reader settings sheet.
        "Settings", "Settings…", "Done", "Theme", "Text", "Editing", "About",
        "Version",
        "System follows your device's light or dark setting. Other themes set their own colors.",
        "Convert a typed double hyphen toward an em dash.",
        // Built-in theme names.
        "System", "Daylight", "Midnight", "Sepia", "Solstice Light",
        "Solstice Dark", "High Contrast",
        // VoiceOver spoken substitutions for concealed non-prose constructs.
        "Code block", "%@ code block", "Mermaid diagram", "Math formula"
    ]

    func testEveryLocalizationCoversTheFullKeySet() throws {
        let bundle = Bundle(for: NSClassFromString("HiMarkdowniOS.MarkdownTextView")!)
        let localizations = bundle.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(localizations.count, 40, "the full language set ships")
        for lang in localizations {
            guard let path = bundle.path(
                      forResource: "Localizable",
                      ofType: "strings",
                      inDirectory: nil,
                      forLocalization: lang
                  ),
                  let table = NSDictionary(contentsOfFile: path) as? [String: String] else {
                XCTFail("missing strings table for \(lang)")
                continue
            }
            for key in keys {
                XCTAssertNotNil(table[key], "\(lang) is missing \"\(key)\"")
                XCTAssertFalse(table[key]?.isEmpty ?? true, "\(lang) has an empty \"\(key)\"")
            }
        }
    }

    func testChineseTranslationsAreNotEnglish() throws {
        let bundle = Bundle(for: NSClassFromString("HiMarkdowniOS.MarkdownTextView")!)
        guard let path = bundle.path(
                  forResource: "Localizable",
                  ofType: "strings",
                  inDirectory: nil,
                  forLocalization: "zh-Hans"
              ),
              let table = NSDictionary(contentsOfFile: path) as? [String: String] else {
            return XCTFail("zh-Hans table missing")
        }
        XCTAssertEqual(table["Undo"], "撤销")
        XCTAssertNotEqual(table["Share"], "Share")
    }
}
