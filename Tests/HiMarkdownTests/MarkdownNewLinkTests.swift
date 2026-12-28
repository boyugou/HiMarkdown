import EditorKit
import MarkdownCore
import XCTest

final class MarkdownNewLinkTests: XCTestCase {
    private func link(_ source: String, selecting words: String) throws -> MarkdownNewLink {
        let range = (source as NSString).range(of: words)
        return try XCTUnwrap(MarkdownNewLink(source: source as NSString, selection: range))
    }

    private func result(
        _ source: String, selecting words: String = "", text: String? = nil, address: String
    ) throws -> String {
        var link = words.isEmpty
            ? try XCTUnwrap(MarkdownNewLink(
                source: source as NSString, selection: NSRange(location: source.utf16.count, length: 0)
            ))
            : try link(source, selecting: words)
        if let text { link.text = text }
        link.address = address
        let edit = try XCTUnwrap(link.edit(in: source as NSString, syntaxOptions: .default))
        let changed = (source as NSString)
            .replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(
            edit.selectedRangeAfterEdit.location,
            NSMaxRange(edit.replacementRange)
                + edit.replacementString.utf16.count - edit.replacementRange.length
        )
        XCTAssertEqual(edit.selectedRangeAfterEdit.length, 0)
        return changed
    }

    func testTheSelectionFillsTheForm() throws {
        let words = try link("Read our site today", selecting: "our site ")
        XCTAssertEqual(words.text, "our site")
        XCTAssertEqual(words.address, "")
        XCTAssertFalse(words.canInsert, "There is no link without an address")

        let address = try link("See https://example.org/map now", selecting: "https://example.org/map")
        XCTAssertEqual(address.text, "")
        XCTAssertEqual(address.address, "https://example.org/map")
        XCTAssertTrue(address.canInsert)
    }

    func testTheLinkTakesThePlaceOfTheWords() throws {
        XCTAssertEqual(
            try result("Read our site today", selecting: "our site ", address: "https://example.org"),
            "Read [our site](https://example.org) today"
        )
        XCTAssertEqual(
            try result("Read ", text: "the map", address: "https://example.org/a b"),
            "Read [the map](<https://example.org/a b>)"
        )
    }

    func testWithoutATextTheAddressShows() throws {
        XCTAssertEqual(try result("See ", address: "https://example.org"), "See <https://example.org>")
        XCTAssertEqual(try result("See ", address: "Notes.md"), "See [Notes.md](Notes.md)")
    }

    func testAnAddressIsCompletedOnlyWhenItIsOneOnTheWeb() throws {
        XCTAssertEqual(try result("", text: "a", address: "example.org/map"), "[a](https://example.org/map)")
        XCTAssertEqual(try result("", text: "a", address: "me@example.com"), "[a](mailto:me@example.com)")
        for address in ["Notes.md", "../Trips/Map.pdf", "#heading", "/index", "tel:123", "notes"] {
            XCTAssertEqual(try result("", text: "a", address: address), "[a](\(address))")
        }
    }

    func testMarkdownInTheTextStaysUnlessItBreaksTheLink() throws {
        XCTAssertEqual(
            try result("", text: "a **bold** one", address: "https://a.example"),
            "[a **bold** one](https://a.example)"
        )
        for text in ["a ] b", "a [b", "`a ](x) b"] {
            let source = try result("", text: text, address: "https://a.example")
            let spans = MarkdownParser().parseInlineSpans(source).filter {
                if case .link = $0.kind { return true }
                return false
            }
            XCTAssertEqual(spans.map(\.sourceRange), [NSRange(location: 0, length: source.utf16.count)], source)
        }
    }

    func testAChangedDocumentIsLeftAlone() throws {
        var link = try link("Read our site today", selecting: "our site")
        link.address = "https://example.org"
        XCTAssertNil(link.edit(in: "Read your site today", syntaxOptions: .default))
        XCTAssertNil(link.edit(in: "Read", syntaxOptions: .default))
    }
}
