import MarkdownCore
import XCTest
@testable import MarkdownExport

final class MarkdownDocumentLanguageTests: XCTestCase {
    private func tag(_ source: String) -> String? {
        MarkdownDocumentLanguage.tag(for: MarkdownParser().parse(source))
    }

    func testTheProseDecidesTheLanguage() {
        let chinese = "# 海边观察笔记\n\n## 观察记录\n\n今天早上潮水退得很远，礁石上能看到许多小螃蟹。\n"
        XCTAssertEqual(tag(chinese), "zh-Hans")
        XCTAssertEqual(tag("# Tide notes\n\nThe water went out early this morning and left the rocks bare.\n"), "en")
        XCTAssertEqual(tag("# Notes\n\nCe matin, la mer s'est retirée très loin et nous avons vu des crabes.\n"), "fr")
        // English code around Chinese prose does not change the answer.
        let code = "\n```swift\n" + String(repeating: "let value = compute(the, next, result)\n", count: 20) + "```\n"
        XCTAssertEqual(tag(chinese + code), "zh-Hans")
    }

    func testFrontMatterCorrectsTheLanguage() {
        XCTAssertEqual(tag("---\nlang: pt-BR\n---\n\nThe water went out early this morning.\n"), "pt-BR")
        XCTAssertEqual(tag("---\nlang: \"en\\\" onload=x\"\n---\n\nThe water went out early this morning.\n"), "en")
    }

    func testAnUnclearDocumentClaimsNoLanguage() {
        XCTAssertNil(tag(""))
        XCTAssertNil(tag("# 42\n\n```\nlet a = 1\n```\n"))
        XCTAssertTrue(MarkdownHTMLExporter.htmlDocument(from: "# 42", title: "42").contains("<html>"))
    }

    @MainActor
    func testEveryPartOfTheBookNamesTheSameLanguage() async throws {
        let source = "# 海边观察笔记\n\n今天早上潮水退得很远，礁石上能看到许多小螃蟹。\n"
        let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "海边")
        XCTAssertTrue(html.contains("<html lang=\"zh-Hans\">"))
        let data = await MarkdownEPUBExporter.epubData(from: source, title: "海边")
        let book = try String(decoding: XCTUnwrap(data), as: UTF8.self)
        XCTAssertTrue(book.contains("<dc:language>zh-Hans</dc:language>"))
        XCTAssertEqual(book.components(separatedBy: "xml:lang=\"zh-Hans\"").count - 1, 3)
        XCTAssertFalse(book.contains("lang=\"en\""))
    }
}
