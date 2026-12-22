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
        // Both images have two points for each point of the diagram, so the
        // height grows by the same step for every node.
        let step = (short.height - 2 * 38) / 2
        XCTAssertEqual(tall.height, 2 * 38 + 39 * step, accuracy: 4 * step)
        XCTAssertEqual(tall.image.size.width, short.image.size.width, accuracy: 60)
        // A short diagram is sharp: the editor shows it at the size of its image.
        XCTAssertEqual(short.image.scale, UIScreen.main.scale, accuracy: 0.1)
        for image in [short.image, tall.image] {
            let pixels = try XCTUnwrap(image.cgImage)
            XCTAssertLessThanOrEqual(max(pixels.width, pixels.height), 8192)
        }
    }

    func testDiagramThatCannotBeDrawnHasNoImage() async throws {
        let driver = try MermaidWebViewDriver(html: html(source: "flowchart TD\n  A -->"))
        let image = await driver.run()
        XCTAssertNil(image)
    }

    private func html(source: String) throws -> String {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "mermaid.bundle", withExtension: "js"))
        return try MermaidDiagramHarness.html(
            source: source, theme: "light", vendoredJS: String(contentsOf: url, encoding: .utf8),
            transparentBackground: true
        )
    }

    /// The image and the distance in points between its first and last rows
    /// that have something drawn.
    private func ink(nodes: Int) async throws -> (image: UIImage, height: CGFloat) {
        let chain = (0..<nodes).map { "N\($0)[Step \($0)]" }.joined(separator: " --> ")
        let drawn = try await MermaidWebViewDriver(html: html(source: "flowchart TD\n  \(chain)")).run()
        let image = try XCTUnwrap(drawn)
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
