import CoreGraphics
import ImageIO
import XCTest
@testable import MarkdownRender
#if canImport(AppKit)
@testable import HiMarkdown
#endif

/// Draws real diagrams with Mermaid, on the Mac and on iPhone. The renderer of the app is not used:
/// what it finishes reaches every editor in the test process.
@MainActor
final class DiagramDrawingTests: XCTestCase {
    private static let renderer = DiagramRenderer {
        #if canImport(AppKit)
        let url = VendoredResource.url("mermaid.bundle", withExtension: "js")
        #else
        let url = Bundle.main.url(forResource: "mermaid.bundle", withExtension: "js")
        #endif
        return url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    private let night = DiagramLook(palette: ThemePalette(theme: .midnight), bodyFontSize: 17)

    private func draw(_ source: String, look: DiagramLook = .paper) async throws -> Diagram {
        let diagram = await Self.renderer.diagram(for: source, look: look)
        return try XCTUnwrap(diagram, source)
    }

    /// A tall diagram used to be cut, or to end in empty space.
    func testDiagramsFillTheirPictures() async throws {
        func chain(_ count: Int) -> String {
            "flowchart TD\n  " + (0..<count).map { "N\($0)[Step \($0)]" }.joined(separator: " --> ")
        }
        let short = try await draw(chain(3)).picture
        let tall = try await draw(chain(40)).picture
        for picture in [short, tall] {
            let pixels = try Pixels(picture)
            let ink = try XCTUnwrap(pixels.ink())
            XCTAssertEqual(ink.minX, picture.size.width - ink.maxX, accuracy: 4, "\(picture.size)")
            XCTAssertEqual(ink.minY, picture.size.height - ink.maxY, accuracy: 4, "\(picture.size)")
            XCTAssertLessThan(ink.minY, 20)
        }
        XCTAssertGreaterThan(tall.size.height, short.size.height * 10)
    }

    /// Mermaid keeps the room of a title above every schedule.
    func testAScheduleWithoutATitleHasNoEmptyRoom() async throws {
        let picture = try await draw("gantt\n  dateFormat YYYY-MM-DD\n  Task: 2026-01-01, 30d").picture
        // The highest thing in it are the faint lines behind the days.
        let ink = try XCTUnwrap(Pixels(picture).ink(over: 0.1))
        XCTAssertLessThan(ink.minY, 12)
        XCTAssertGreaterThan(ink.maxY, picture.size.height - 12)
    }

    func testADiagramTakesTheColorsOfThePageAndHasNoBackground() async throws {
        let source = "flowchart LR\n  A[First] -->|then| B[Second]"
        for look in [DiagramLook.paper, night] {
            let pixels = try Pixels(await draw(source, look: look).picture)
            XCTAssertEqual(pixels.color(x: 1, y: 1).alpha, 0)
            // The text is the strongest contrast to the page.
            let ink = pixels.opaque.map(\.brightness)
            if look.isDark {
                XCTAssertGreaterThan(ink.max() ?? 0, 0.8)
                XCTAssertLessThan(ink.min() ?? 1, 0.4, "the boxes are dark")
            } else {
                XCTAssertLessThan(ink.min() ?? 1, 0.2)
                XCTAssertGreaterThan(ink.max() ?? 0, 0.9, "the boxes are light")
            }
        }
    }

    func testTheTextHasTheSizeOfThePage() async throws {
        let source = "sequenceDiagram\n  Ann->>Bo: Hello"
        let usual = try await draw(source, look: DiagramLook(palette: ThemePalette(theme: .system), bodyFontSize: 17))
        let large = try await draw(source, look: DiagramLook(palette: ThemePalette(theme: .system), bodyFontSize: 30))
        XCTAssertGreaterThan(large.picture.size.height, usual.picture.size.height * 1.1)
    }

    /// Journeys lost all of their labels: they were HTML inside of the drawing.
    func testAJourneyShowsItsLabels() async throws {
        let svg = try await draw("journey\n  title My day\n  section Morning\n    Make tea: 5: Me").svg
        XCTAssertFalse(svg.contains("foreignObject"))
        for label in ["My day", "Morning", "Make tea", "Me"] { XCTAssertTrue(svg.contains(label), label) }
    }

    /// Mermaid took the dollar signs for a formula, and the whole message was missing.
    func testAMessageWithDollarSignsIsShown() async throws {
        let svg = try await draw("sequenceDiagram\n  Ann->>Bo: costs $$x^2$$ now").svg
        XCTAssertTrue(svg.contains("costs $$x^2$$ now"))
    }

    func testADiagramKeepsTheThemeItNamesOnAPageOfThatKind() async throws {
        let picture = try await draw("%%{init: {'theme': 'dark'}}%%\nflowchart LR\n  A[First] --> B[Second]").picture
        let corner = try Pixels(picture).color(x: 8, y: Int(picture.size.height / 2))
        XCTAssertEqual(corner.alpha, 1, accuracy: 0.02)
        XCTAssertLessThan(corner.brightness, 0.2)
    }

    /// The rules in the style sheet of a diagram begin with its identifier.
    func testDiagramsInOnePageDoNotShareRules() async throws {
        let first = try await draw("flowchart LR\n  A --> B").svg
        let second = try await draw("flowchart LR\n  A --> C").svg
        func identifier(_ svg: String) -> Substring? { svg.split(separator: "id=\"").dropFirst().first?
            .prefix { $0 != "\"" }
        }
        XCTAssertNotNil(identifier(first))
        XCTAssertNotEqual(identifier(first), identifier(second))
    }

    /// The names of settings and colors change between versions of Mermaid.
    func testDrawsEveryType() async throws {
        let sources = [
            "flowchart LR\n  A[One] -->|label| B{Two}\n  subgraph Group\n  B\n  end",
            "sequenceDiagram\n  Ann->>Bo: Hello\n  Note right of Bo: Thinks",
            "classDiagram\n  Animal <|-- Duck\n  Animal : +int age",
            "stateDiagram-v2\n  [*] --> Still\n  Still --> [*]",
            "erDiagram\n  CUSTOMER ||--o{ ORDER : places",
            "gantt\n  dateFormat YYYY-MM-DD\n  section Work\n  A task :a1, 2026-01-01, 30d",
            "pie title Pets\n  \"Dogs\" : 3\n  \"Cats\" : 1",
            "mindmap\n  root((Topic))\n    Origins\n    Uses",
            "timeline\n  title History\n  2002 : One\n  2004 : Two",
            "journey\n  title Day\n  section Morning\n    Tea: 5: Me",
            "gitGraph\n  commit\n  branch develop\n  commit\n  checkout main\n  merge develop",
            "quadrantChart\n  x-axis Low --> High\n  y-axis Low --> High\n  A: [0.3, 0.6]",
            "xychart-beta\n  x-axis [a, b, c]\n  bar [1, 2, 3]\n  line [2, 3, 1]",
            "requirementDiagram\n  requirement one {\n  id: 1\n  text: words\n  risk: high\n  verifymethod: test\n  }",
            "sankey-beta\n\nA,B,10\nB,C,5",
            "C4Context\n  Person(a, \"Customer\")\n  System(b, \"Bank\")\n  Rel(a, b, \"Uses\")",
            "block-beta\n  columns 2\n  a b\n  c:2",
            "kanban\n  Todo\n    [Write]\n  Done\n    [Read]",
            "packet-beta\n0-15: \"Source\"\n16-31: \"Destination\"",
            "architecture-beta\n  service db(database)[Database]\n  service server(server)[Server]\n  db:L -- R:server",
            "radar-beta\n  axis a[\"A\"], b[\"B\"], c[\"C\"]\n  curve one[\"One\"]{1, 2, 3}",
            "treemap-beta\n\"All\"\n  \"One\": 12\n  \"Two\": 20",
            "venn-beta\n  set A[\"Fast\"]\n  set B[\"Cheap\"]\n  union A,B[\"Rare\"]",
            "ishikawa-beta\n  Late\n  People\n    Too few",
            "treeView-beta\n  \"docs\"\n    \"guide.md\"",
            "zenuml\n  Alice->John: Hello",
        ]
        for source in sources {
            let diagram = await Self.renderer.diagram(for: source, look: night)
            let name = source.prefix { $0 != "\n" }
            guard let diagram else { XCTFail("\(name) is not drawn"); continue }
            // On a dark page, something light has to be there.
            let brightest = try Pixels(diagram.picture).opaque.map(\.brightness).max() ?? 0
            XCTAssertGreaterThan(brightest, 0.7, String(name))
        }
    }

    func testADiagramWithAThemeOfItsOwnKeepsIt() async throws {
        let source = "flowchart LR\n  A --> B"
        let dark = try await draw("---\nconfig:\n  theme: dark\n---\n" + source).picture
        let pixels = try Pixels(dark)
        let center = pixels.color(x: pixels.width / 2, y: 6)
        XCTAssertGreaterThan(center.alpha, 0.98, "colors for a dark page need a dark panel on a light one")
        XCTAssertLessThan(center.brightness, 0.3)
        let forest = try await draw("%%{init: {\"theme\": \"forest\"}}%%\n" + source).picture
        XCTAssertEqual(try Pixels(forest).color(x: 1, y: 1).alpha, 0)
    }

    /// A document must not tell a server that somebody reads it, and must not run its own script.
    func testADiagramLoadsNoPictureAndRunsNoScript() async throws {
        let server = try SilentServer()
        let picture = "img: \"https://127.0.0.1:\(server.port)/a.png\", label: \"Name\", w: 60, h: 60"
        let drawn = await Self.renderer.diagram(for: "flowchart LR\n  A@{ \(picture) } --> B[Next]", look: .paper)
        XCTAssertFalse(server.wasCalled, "the drawing asked for the picture")
        XCTAssertEqual(drawn?.svg.contains("Next"), true)
        let label = "\"<img src=x onerror='alert()'>One\""
        let script = try await draw("flowchart LR\n  A[\(label)] --> B\n  click B call launch()").svg
        for forbidden in ["<img", "<script", "launch"] { XCTAssertFalse(script.contains(forbidden), script) }
    }

    /// Three pixels for a point need gigabytes for a diagram with thousands of shapes.
    func testAVeryLargePictureHasFewerPixels() async throws {
        let picture = try await draw("flowchart LR\n  A --> B").picture
        let usual = try Pixels(picture, pixelsPerPoint: 2)
        XCTAssertEqual(CGFloat(usual.width), picture.size.width * 2, accuracy: 1)
        let limited = try Pixels(picture, pixelsPerPoint: 2, mostPixels: 10000)
        XCTAssertLessThan(limited.width * limited.height, 11000)
        XCTAssertEqual(
            CGFloat(limited.width) / CGFloat(limited.height), picture.size.width / picture.size.height, accuracy: 0.2
        )
    }

    func testAMistakeHasNoPicture() async {
        let diagram = await Self.renderer.diagram(for: "flowchart TD\n  A -->", look: .paper)
        XCTAssertNil(diagram)
    }
}

/// Listens on a port of this device, answers nobody, and knows whether somebody called.
private final class SilentServer {
    let port: UInt16
    private let descriptor: Int32

    init() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let isListening = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, size) == 0 && listen(listener, 8) == 0 && getsockname(listener, $0, &size) == 0
            }
        }
        descriptor = listener
        port = UInt16(bigEndian: address.sin_port)
        guard isListening else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    }

    deinit { close(descriptor) }

    var wasCalled: Bool {
        var request = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        return poll(&request, 1, 0) > 0
    }
}

/// The pixels of a picture, one for a point if nothing else is asked for.
private struct Pixels {
    struct Color {
        var brightness: Double
        var alpha: Double
    }

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ picture: DiagramPicture, pixelsPerPoint: CGFloat = 1, mostPixels: CGFloat = 40_000_000) throws {
        let data = try XCTUnwrap(picture.pngData(pixelsPerPoint: pixelsPerPoint, mostPixels: mostPixels))
        let image = try XCTUnwrap(
            CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        )
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        (self.width, self.height, self.bytes) = (width, height, bytes)
    }

    func color(x: Int, y: Int) -> Color {
        let pixel = bytes[(y * width + x) * 4..<(y * width + x) * 4 + 4].map { Double($0) / 255 }
        return Color(brightness: (pixel[0] + pixel[1] + pixel[2]) / 3, alpha: pixel[3])
    }

    var opaque: [Color] {
        (0..<height).flatMap { y in (0..<width).map { color(x: $0, y: y) } }.filter { $0.alpha > 0.98 }
    }

    /// What is around everything that is drawn with more than this opacity.
    func ink(over opacity: Double = 0.4) -> CGRect? {
        var box: CGRect?
        for y in 0..<height {
            for x in 0..<width where color(x: x, y: y).alpha > opacity {
                let pixel = CGRect(x: x, y: y, width: 1, height: 1)
                box = box?.union(pixel) ?? pixel
            }
        }
        return box
    }
}
