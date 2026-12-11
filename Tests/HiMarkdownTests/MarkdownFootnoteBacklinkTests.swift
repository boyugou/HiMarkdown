import Foundation
import XCTest
@testable import MarkdownExport

final class MarkdownFootnoteBacklinkTests: XCTestCase {
    func testEachEmittedReferenceHasItsOwnBacklinkAcrossBlockRenderers() throws {
        let source = """
        [TOC]

        # Heading[^field]

        Paragraph[^field].

        | Test | Value |
        | --- | --- |
        | Cell | Citation[^field] |

        > Simple quote[^field].

        > ## Quoted heading[^field]

        - List item[^field].

        [^field]: Shared note.
        """
        let document = try parse(source)
        let references = try referenceIDs(to: "fn:1", in: document)
        XCTAssertEqual(references, (1...6).map { "fnref:1:\($0)" })
        XCTAssertEqual(try backlinkTargets(from: "fn:1", in: document), references)
        let tocLink = try XCTUnwrap(document.nodes(forXPath: "/div/nav/ul/li/a").first as? XMLElement)
        XCTAssertTrue(try XCTUnwrap(tocLink.attribute(forName: "href")?.stringValue).hasPrefix("#"))
        XCTAssertEqual(tocLink.children?.compactMap { ($0 as? XMLElement)?.name }, ["sup"])
        XCTAssertEqual(tocLink.elements(forName: "sup").first?.children?.first?.kind, .text)
        try assertUniqueIDs(in: document)
    }

    func testNumericSuffixesInLabelsDoNotMergeCitations() throws {
        let source = """
        First[^a]. Other[^a-2]. Again[^a].

        [^a]: First note.
        [^a-2]: Another note.
        """
        let document = try parse(source)
        let notes = try document.nodes(forXPath: "//section[@class='footnotes']/ol/li").compactMap { $0 as? XMLElement }
        let counts = try notes.map { note in
            let id = try XCTUnwrap(note.attribute(forName: "id")?.stringValue)
            let references = try referenceIDs(to: id, in: document)
            XCTAssertEqual(try backlinkTargets(from: id, in: document), references)
            return references.count
        }
        XCTAssertEqual(counts, [2, 1])
        try assertUniqueIDs(in: document)
    }

    func testQuotedHeadingKeepsItsAnchorWhenItMatchesAFootnoteLabel() throws {
        let document = try parse("""
        > ## fn-notes
        > [Jump](#fn-notes)

        A reference[^notes].

        [^notes]: The note.
        """)
        let heading = try document.nodes(forXPath: "/div/blockquote/h2/@id").first
        XCTAssertEqual(heading?.stringValue, "fn-notes")
        let jump = try document.nodes(forXPath: "/div/blockquote/p/a/@href").first
        XCTAssertEqual(jump?.stringValue, "#fn-notes")
        try assertUniqueIDs(in: document)
    }

    func testAReferenceInAnUnusedNoteCreatesNoBacklink() throws {
        let document = try parse("Main[^field].\n\n[^unused]: Orphan cites [^field].\n[^field]: Shared note.")
        XCTAssertEqual(try referenceIDs(to: "fn:2", in: document), ["fnref:2:1"])
        XCTAssertEqual(try backlinkTargets(from: "fn:2", in: document), ["fnref:2:1"])
    }

    func testLinkedDefinitionsCanCiteEachOther() throws {
        let document = try parse("""
        Main[^one].

        [^one]: The first note points to [^two].
        [^two]: The second note returns to [^one].
        """)
        XCTAssertEqual(try referenceIDs(to: "fn:1", in: document), ["fnref:1:1", "fnref:1:2"])
        XCTAssertEqual(try backlinkTargets(from: "fn:1", in: document), ["fnref:1:1", "fnref:1:2"])
        XCTAssertEqual(try referenceIDs(to: "fn:2", in: document), ["fnref:2:1"])
        XCTAssertEqual(try backlinkTargets(from: "fn:2", in: document), ["fnref:2:1"])
    }

    func testAuthoredFragmentIdentifiersAreReservedAcrossScopes() throws {
        let source = """
        <div id="fn:1">Author's anchor</div>

        > <div id="f&#110;&#58;2">An encoded anchor in a quote</div>

        Main[^note].

        [^note]: Shared note.

        <div id="fnref&#58;3:1">Another authored target</div>
        """
        let document = try parse(source)
        let expectedReference = ["fnref:4:1"]
        XCTAssertEqual(try referenceIDs(to: "fn:4", in: document), expectedReference)
        XCTAssertEqual(try backlinkTargets(from: "fn:4", in: document), expectedReference)
        try assertUniqueIDs(in: document)
    }

    func testPreservesCodeIndentationInsideDefinition() throws {
        let document = try parse("""
        Main[^one].

        [^one]: Intro.

                Sample[^two]
        \t\tMore[^two]

        [^two]: This note is only mentioned in code.
        """)
        let code = try document.nodes(forXPath: "//section//pre/code").first?.stringValue
        XCTAssertEqual(code, "Sample[^two]\nMore[^two]")
        XCTAssertEqual(try referenceIDs(to: "fn:2", in: document), [])
        XCTAssertTrue(try document.nodes(forXPath: "//li[@id='fn:2']").isEmpty)
    }

    func testAlertWithItsOwnDefinitionEmitsBacklinks() throws {
        let document = try parse("""
        > [!NOTE]
        > Inline citation[^local].
        > [^local]: A note defined inside the callout.
        """)
        XCTAssertEqual(try referenceIDs(to: "fn:1", in: document), ["fnref:1:1"])
        XCTAssertEqual(try backlinkTargets(from: "fn:1", in: document), ["fnref:1:1"])
    }

    func testColonAfterInlineReferenceDoesNotMakeItADefinition() throws {
        let document = try parse("Citation[^note]: explanation.\n\n[^note]: Note.")
        XCTAssertEqual(try referenceIDs(to: "fn:1", in: document), ["fnref:1:1"])
        XCTAssertEqual(try backlinkTargets(from: "fn:1", in: document), ["fnref:1:1"])
    }

    private func parse(_ markdown: String) throws -> XMLDocument {
        let body = XHTMLWellFormedness.normalize(MarkdownHTMLExporter.htmlBody(from: markdown))
        return try XMLDocument(xmlString: "<div>\(body)</div>", options: [])
    }

    private func referenceIDs(to id: String, in document: XMLDocument) throws -> [String] {
        try document.nodes(forXPath: "//sup[a/@href='#\(id)']/@id").compactMap(\.stringValue)
    }

    private func backlinkTargets(from id: String, in document: XMLDocument) throws -> [String] {
        try document.nodes(forXPath: "//li[@id='\(id)']/a[@class='footnote-backref']/@href")
            .compactMap { $0.stringValue.map { String($0.dropFirst()) } }
    }

    private func assertUniqueIDs(in document: XMLDocument, file: StaticString = #filePath, line: UInt = #line) throws {
        let ids = try document.nodes(forXPath: "//@id").compactMap(\.stringValue)
        XCTAssertEqual(ids.count, Set(ids).count, file: file, line: line)
    }
}
