import MarkdownCore
import PDFKit
import XCTest
@testable import MarkdownExport

/// The parts of a PDF export that need no web view.
@MainActor
final class PDFFinishingTests: XCTestCase {
    func testThePaperFollowsTheRegion() {
        for region in [Locale.Region.unitedStates, .canada, .mexico, .philippines] {
            XCTAssertEqual(PDFPageSetup.Paper.usual(in: region), .usLetter)
        }
        for region in [Locale.Region.chinaMainland, .germany, .japan, .brazil, nil] {
            XCTAssertEqual(PDFPageSetup.Paper.usual(in: region), .a4)
        }
    }

    func testTheLastChoiceIsRemembered() throws {
        let name = "PDFFinishingTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = PDFPageSetup.stored(in: defaults)
        XCTAssertEqual(first, PDFPageSetup(
            paper: .usual(in: Locale.current.region), margins: .normal,
            numbersPages: true, startsHeadingsOnNewPage: false
        ))

        let choice = PDFPageSetup(paper: .a5, margins: .wide, numbersPages: false, startsHeadingsOnNewPage: true)
        choice.store(in: defaults)
        XCTAssertEqual(PDFPageSetup.stored(in: defaults), choice)
    }

    func testInformationFromFrontMatter() {
        func information(_ frontMatter: String) -> PDFDocumentInformation {
            PDFDocumentInformation(source: "---\n\(frontMatter)\n---\n\nauthor: Not this one\n", title: "File")
        }
        let list =
            information(
                "title: 'It: a title'\nauthor: [Lin Yue, \"Doe, Jane\"]\nkeywords:\n  - tide\n  - \"rock pool\"\ndate: 2026"
            )
        XCTAssertEqual(list.title, "It: a title")
        XCTAssertEqual(list.author, "Lin Yue, Doe, Jane")
        XCTAssertEqual(list.keywords, ["tide", "rock pool"])
        XCTAssertNil(list.subject)

        let tags = information("subject: Tides\ntags: [a, b]\nsubtitle: No")
        XCTAssertEqual(tags.title, "File")
        XCTAssertEqual(tags.subject, "Tides")
        XCTAssertEqual(tags.keywords, ["a", "b"])
        XCTAssertNil(tags.author)
    }

    func testFinishedPagesKeepTheirTextAndGainNavigation() throws {
        var navigation = PDFNavigation()
        let second = PDFNavigation.Place(page: 1, point: CGPoint(x: 54, y: 300))
        let web = try XCTUnwrap(URL(string: "https://example.com/a"))
        navigation.links = [
            .init(page: 0, rect: CGRect(x: 60, y: 200, width: 80, height: 14), goal: .web(web)),
            .init(page: 0, rect: CGRect(x: 60, y: 160, width: 80, height: 14), goal: .place(second))
        ]
        // The document begins below its top level and skips a level later.
        navigation.bookmarks = [
            .init(title: "Intro", level: 2, place: .init(page: 0, point: CGPoint(x: 54, y: 400))),
            .init(title: "One", level: 1, place: second),
            .init(title: "Deep", level: 4, place: second),
            .init(title: "Deeper", level: 5, place: second),
            .init(title: "Two", level: 1, place: .init(page: 2, point: CGPoint(x: 54, y: 400)))
        ]
        var information = PDFDocumentInformation(source: "", title: "标题")
        information.author = "Lin Yue"
        let finisher = PDFFinisher(
            navigation: navigation, information: information, numbersPages: true, bottomMargin: 54
        )
        let document = try XCTUnwrap(PDFDocument(data: finisher.data(from: pages(["First", "Second", "Third"]))))

        XCTAssertEqual(document.pageCount, 3)
        XCTAssertEqual(
            (0..<3).map { document.page(at: $0)?.string?.split(whereSeparator: \.isWhitespace).map(String.init) },
            [["First", "1"], ["Second", "2"], ["Third", "3"]]
        )
        let links = try XCTUnwrap(document.page(at: 0)).annotations
        XCTAssertEqual(links.map(\.bounds), navigation.links.map(\.rect))
        XCTAssertEqual(links.first?.url, web)
        let destination = try XCTUnwrap(links.last?.destination)
        XCTAssertEqual(destination.page.map(document.index(for:)), 1)
        XCTAssertEqual(destination.point.y, 300, accuracy: 10)

        let outline = try XCTUnwrap(document.outlineRoot)
        XCTAssertEqual((0..<outline.numberOfChildren).map { outline.child(at: $0)?.label }, ["Intro", "One", "Two"])
        XCTAssertEqual(outline.child(at: 1)?.child(at: 0)?.label, "Deep")
        XCTAssertEqual(outline.child(at: 1)?.child(at: 0)?.child(at: 0)?.label, "Deeper")
        XCTAssertEqual(outline.child(at: 2)?.destination?.page.map(document.index(for:)), 2)
        XCTAssertEqual(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, "标题")
        XCTAssertEqual(document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String, "Lin Yue")
    }

    /// The document is worth more than its bookmarks, and the colors of a
    /// measurement that failed must not be on its pages.
    func testAFailedMeasurementStillGivesTheDocument() async throws {
        struct Failure: Error {}
        var loads = 0
        let composer = PDFComposer(
            load: { loads += 1 },
            run: { _, _ in throw Failure() },
            printPages: { try self.pages(["Text"]) }
        )
        let data = try await composer.data(
            source: "# Text", parsed: MarkdownParser().parse("# Text"), title: "T", setup: PDFPageSetup()
        )
        XCTAssertEqual(loads, 2, "the page is loaded again after the failure")
        XCTAssertEqual(PDFDocument(data: data)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), "Text")
    }

    func testPaintedBoxesFollowTransformsClipsAndForms() throws {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 200)
        let context = try XCTUnwrap(CGDataConsumer(data: data).flatMap {
            CGContext(consumer: $0, mediaBox: &box, nil)
        })
        func color(_ number: Int) {
            context.setFillColor(red: 0, green: CGFloat(number >> 8) / 255, blue: CGFloat(number & 255) / 255, alpha: 1)
        }
        context.beginPage(mediaBox: &box)
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 5, height: 5))
        context.saveGState()
        context.translateBy(x: 10, y: 20)
        context.scaleBy(x: 2, y: 2)
        color(7)
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 10))
        context.restoreGState()
        color(300)
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 100, width: 50, height: 50))
        context.fill(CGRect(x: 20, y: 80, width: 100, height: 40))
        context.restoreGState()
        context.endPage()
        context.beginPage(mediaBox: &box)
        color(7)
        context.fill(CGRect(x: 1, y: 2, width: 3, height: 4))
        context.endPage()
        context.closePDF()
        let document = try XCTUnwrap(CGDataProvider(data: data).flatMap(CGPDFDocument.init))

        let boxes = PDFPaintedBoxes(document: document)

        XCTAssertEqual(boxes[7], [
            .init(page: 0, rect: CGRect(x: 10, y: 20, width: 60, height: 20)),
            .init(page: 1, rect: CGRect(x: 1, y: 2, width: 3, height: 4))
        ])
        XCTAssertEqual(boxes[300], [.init(page: 0, rect: CGRect(x: 20, y: 100, width: 30, height: 20))])
        XCTAssertEqual(boxes[1], [])
        XCTAssertEqual(boxes[nil], [])
    }

    private func pages(_ texts: [String]) throws -> CGPDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 420, height: 595)
        let context = try XCTUnwrap(CGDataConsumer(data: data).flatMap {
            CGContext(consumer: $0, mediaBox: &box, nil)
        })
        for text in texts {
            context.beginPage(mediaBox: &box)
            context.textPosition = CGPoint(x: 60, y: 400)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text)), context)
            context.endPage()
        }
        context.closePDF()
        return try XCTUnwrap(CGDataProvider(data: data).flatMap(CGPDFDocument.init))
    }
}
