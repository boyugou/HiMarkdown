import UIKit
import XCTest
@testable import HiMarkdowniOS
@testable import MarkdownRender

/// Draws real diagrams in the app's offscreen web view.
@MainActor
final class MermaidDiagramImageTests: XCTestCase {
    func testShortAndTallDiagramsAreDrawnInFull() async throws {
        let short = try await ink(nodes: 3)
        let tall = try await ink(nodes: 40)
        XCTAssertGreaterThan(short.height, 200)
        // Every node adds the same height, which depends on the fonts.
        let step = try await (ink(nodes: 5).height - short.height) / 2
        XCTAssertEqual(tall.height, short.height + 37 * step, accuracy: step)
        XCTAssertEqual(tall.image.size.width, short.image.size.width, accuracy: 60)
        // A short diagram is sharp: the editor shows it at the size of its image.
        XCTAssertEqual(short.image.scale, UIScreen.main.scale, accuracy: 0.1)
        for image in [short.image, tall.image] {
            let pixels = try XCTUnwrap(image.cgImage)
            XCTAssertLessThanOrEqual(max(pixels.width, pixels.height), 8192)
        }
    }

    func testDiagramThatCannotBeDrawnHasNoImage() async throws {
        guard case .refused = try await draw("flowchart TD\n  A -->") else { return XCTFail("Expected a refusal") }
    }

    /// Again if the web view does not answer in time, as the app does.
    private func draw(_ source: String) async throws -> DiagramDrawing<UIImage> {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "mermaid.bundle", withExtension: "js"))
        let html = try MermaidDiagramHarness.html(
            source: source, theme: "light", vendoredJS: String(contentsOf: url, encoding: .utf8),
            transparentBackground: true
        )
        for _ in 0..<2 {
            let drawing = await MermaidWebViewDriver(html: html).run()
            if case .unanswered = drawing { continue }
            return drawing
        }
        return await MermaidWebViewDriver(html: html).run()
    }

    /// The image and the distance in points between its first and last rows
    /// that have something drawn.
    private func ink(nodes: Int) async throws -> (image: UIImage, height: CGFloat) {
        let chain = (0..<nodes).map { "N\($0)[Step \($0)]" }.joined(separator: " --> ")
        let drawn = try await draw("flowchart TD\n  \(chain)")
        let image = try XCTUnwrap(drawn.picture)
        let width = 100, height = Int(image.size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let cgImage = try XCTUnwrap(small.cgImage)
        let data = try XCTUnwrap(cgImage.dataProvider?.data) as Data
        let rows = (0..<height).filter { row in
            (0..<width).contains { data[row * cgImage.bytesPerRow + $0 * 4 + 3] > 60 }
        }
        return (image, CGFloat((rows.last ?? 0) - (rows.first ?? 0)))
    }
}
