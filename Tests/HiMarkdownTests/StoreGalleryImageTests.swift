import ImageIO
import XCTest

final class StoreGalleryImageTests: XCTestCase {
    func testStoreGalleryImagesDecodeAtTheirUploadDimensions() throws {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let gallery = packageRoot.appendingPathComponent("docs/images/store-gallery")
        let opaqueAlphaModes: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        for (device, width, height) in [("mac", 2560, 1600), ("iphone", 1206, 2622), ("ipad", 2064, 2752)] {
            let cards = try FileManager.default.contentsOfDirectory(
                at: gallery.appendingPathComponent(device),
                includingPropertiesForKeys: nil
            )
            .filter { $0.pathExtension == "jpg" }
            XCTAssertFalse(cards.isEmpty, "Missing \(device) store gallery")
            for card in cards {
                let source = try XCTUnwrap(CGImageSourceCreateWithURL(card as CFURL, nil), card.lastPathComponent)
                XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg", card.lastPathComponent)
                let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), card.lastPathComponent)
                XCTAssertEqual(image.width, width, card.lastPathComponent)
                XCTAssertEqual(image.height, height, card.lastPathComponent)
                XCTAssertTrue(opaqueAlphaModes.contains(image.alphaInfo), card.lastPathComponent)
            }
        }
    }
}
