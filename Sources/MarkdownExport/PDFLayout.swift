import CoreGraphics
import Foundation

/// What the measured page holds, as `PDFLayoutScripts.paint` reports it. The
/// numbers are the colors of the elements.
struct PDFLayout: Decodable {
    struct Link: Decodable {
        let boxes: [Int]
        /// The element that a link inside the document leads to.
        let place: Int?
        let url: String?
    }

    struct Heading: Decodable {
        let box: Int
        let level: Int
        let title: String
    }

    struct Table: Decodable {
        /// The first cell of the header and of the last row.
        let header: Int
        let lastRow: Int
    }

    let links: [Link]
    let headings: [Heading]
    let tables: [Table]
    let page: Int?
    let ruler: Int?

    var isEmpty: Bool {
        links.isEmpty && headings.isEmpty && tables.isEmpty
    }

    init(scriptResult: Any?) throws {
        guard let scriptResult, JSONSerialization.isValidJSONObject(scriptResult) else {
            throw CocoaError(.coderReadCorrupt)
        }
        self = try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: scriptResult))
    }
}

/// The links and bookmarks of a PDF file, with their places on its pages.
struct PDFNavigation {
    struct Place: Hashable {
        let page: Int
        /// The upper left corner of the element, in the coordinates of the page.
        let point: CGPoint
    }

    enum Goal: Hashable {
        case web(URL)
        case place(Place)
    }

    struct Link: Equatable {
        let page: Int
        let rect: CGRect
        let goal: Goal
    }

    struct Bookmark: Equatable {
        let title: String
        let level: Int
        let place: Place
    }

    var links: [Link] = []
    var bookmarks: [Bookmark] = []

    init() {}

    init(layout: PDFLayout, boxes: PDFPaintedBoxes) {
        func place(_ number: Int?) -> Place? {
            boxes[number].first.map { Place(page: $0.page, point: CGPoint(x: $0.rect.minX, y: $0.rect.maxY)) }
        }
        links = layout.links.flatMap { link -> [Link] in
            guard let goal = place(link.place).map(Goal.place) ?? link.url.flatMap(URL.init(string:)).map(Goal.web)
            else { return [] }
            return Self.lines(link.boxes.flatMap { boxes[$0] }).map { Link(page: $0.page, rect: $0.rect, goal: goal) }
        }
        bookmarks = layout.headings.compactMap { heading in
            guard !heading.title.isEmpty, let place = place(heading.box) else { return nil }
            return Bookmark(title: heading.title, level: heading.level, place: place)
        }
    }

    /// One box for each line of a link: a picture and the line of text it stands
    /// in belong together, two lines of text do not.
    private static func lines(_ boxes: [PDFPaintedBoxes.Box]) -> [PDFPaintedBoxes.Box] {
        boxes.reduce(into: []) { lines, box in
            let match = lines.firstIndex { line in
                let shared = line.rect.insetBy(dx: -1, dy: 0).intersection(box.rect)
                return line.page == box.page && shared.height > min(line.rect.height, box.rect.height) / 2
            }
            if let match { lines[match].rect = lines[match].rect.union(box.rect) } else { lines.append(box) }
        }
    }
}
