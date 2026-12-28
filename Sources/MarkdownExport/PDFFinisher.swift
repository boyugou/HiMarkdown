import CoreGraphics
import CoreText
import Foundation

/// Writes the printed pages into the final file and adds what WebKit leaves out:
/// links, bookmarks, page numbers and the information about the document. The
/// pages are copied as they are, so their text stays text.
struct PDFFinisher {
    let navigation: PDFNavigation
    let information: PDFDocumentInformation
    let numbersPages: Bool
    /// The height of the empty strip below the text.
    let bottomMargin: CGFloat

    func data(from document: CGPDFDocument) throws -> Data {
        let data = NSMutableData()
        guard document.numberOfPages > 0, let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: nil, documentInformation as CFDictionary)
        else { throw CocoaError(.fileWriteUnknown) }

        let links = Dictionary(grouping: navigation.links, by: \.page)
        let places = Set(navigation.links.compactMap { link -> PDFNavigation.Place? in
            if case let .place(place) = link.goal { place } else { nil }
        })
        let placesOnPage = Dictionary(grouping: places, by: \.page)
        for index in 0..<document.numberOfPages {
            guard let page = document.page(at: index + 1) else { continue }
            var box = page.getBoxRect(.mediaBox)
            context.beginPage(mediaBox: &box)
            context.saveGState()
            context.drawPDFPage(page)
            context.restoreGState()
            if numbersPages, document.numberOfPages > 1 { drawNumber(index + 1, in: box, context: context) }
            for link in links[index] ?? [] {
                switch link.goal {
                case let .web(url): context.setURL(url as CFURL, for: link.rect)
                case let .place(place): context.setDestination(Self.name(of: place), for: link.rect)
                }
            }
            for place in placesOnPage[index] ?? [] {
                context.addDestination(Self.name(of: place), at: Self.landing(at: place))
            }
            context.endPage()
        }
        if !navigation.bookmarks.isEmpty { CGPDFContextSetOutline(context, outline as CFDictionary) }
        context.closePDF()
        return data as Data
    }

    private var documentInformation: [CFString: Any] {
        var values: [CFString: Any] = [
            kCGPDFContextTitle: information.title,
            kCGPDFContextCreator: "Hi Markdown"
        ]
        values[kCGPDFContextAuthor] = information.author
        values[kCGPDFContextSubject] = information.subject
        if !information.keywords.isEmpty { values[kCGPDFContextKeywords] = information.keywords }
        return values
    }

    private func drawNumber(_ number: Int, in box: CGRect, context: CGContext) {
        let font = CTFontCreateUIFontForLanguage(.system, 9, nil) ?? CTFontCreateWithName(
            "Helvetica" as CFString,
            9,
            nil
        )
        let attributes = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(gray: 0.4, alpha: 1)
        ] as CFDictionary
        guard let text = CFAttributedStringCreate(nil, String(number) as CFString, attributes) else { return }
        let line = CTLineCreateWithAttributedString(text)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textMatrix = .identity
        context.textPosition = CGPoint(
            x: box.midX - width / 2, y: box.minY + (bottomMargin - CTFontGetCapHeight(font)) / 2
        )
        CTLineDraw(line, context)
    }

    private static func name(of place: PDFNavigation.Place) -> CFString {
        "\(place.page + 1)-\(place.point.x)-\(place.point.y)" as CFString
    }

    /// Leaves a little space above the element that a link leads to.
    private static func landing(at place: PDFNavigation.Place) -> CGPoint {
        CGPoint(x: 0, y: place.point.y + 8)
    }

    /// Headings below the first level of the document are inside the heading before
    /// them, also where the document skips a level.
    private var outline: [CFString: Any] {
        func entries(_ bookmarks: ArraySlice<PDFNavigation.Bookmark>) -> [[CFString: Any]] {
            var result: [[CFString: Any]] = []
            var rest = bookmarks
            while let first = rest.popFirst() {
                let children = rest.prefix { $0.level > first.level }
                rest = rest.dropFirst(children.count)
                var entry: [CFString: Any] = [
                    kCGPDFOutlineTitle: first.title,
                    kCGPDFOutlineDestination: first.place.page + 1,
                    kCGPDFOutlineDestinationRect: CGRect(
                        origin: Self.landing(at: first.place), size: .zero
                    ).dictionaryRepresentation
                ]
                if !children.isEmpty { entry[kCGPDFOutlineChildren] = entries(children) }
                result.append(entry)
            }
            return result
        }
        return [kCGPDFOutlineChildren: entries(navigation.bookmarks[...])]
    }
}
