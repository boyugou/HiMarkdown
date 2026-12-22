import ImageIO
import XCTest

final class StoreGalleryImageTests: XCTestCase {
    private struct Device {
        let name: String, width: Int, height: Int, cards: [String]
    }

    private static let devices = [
        Device(
            name: "mac", width: 2560, height: 1600,
            cards: ["01-edit", "02-outline", "03-diagrams", "04-source"]
        ),
        Device(name: "iphone", width: 1206, height: 2622, cards: ["01-edit", "02-outline", "03-diagrams"]),
        Device(name: "ipad", width: 2752, height: 2064, cards: ["01-edit", "02-outline", "03-diagrams"])
    ]

    /// The store takes these sizes without transparency. Every language that has
    /// a description for the gallery has the same cards for every device.
    func testEveryLanguageHasTheSameCardsAtTheirUploadDimensions() throws {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let gallery = packageRoot.appendingPathComponent("docs/images/store-gallery")
        let languages = try FileManager.default
            .contentsOfDirectory(
                at: packageRoot.appendingPathComponent("Packaging/Gallery"),
                includingPropertiesForKeys: nil
            )
            .filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }
        XCTAssertEqual(languages.sorted(), ["en-US", "zh-Hans"])
        let folders = try FileManager.default.contentsOfDirectory(atPath: gallery.path).filter { !$0.hasPrefix(".") }
        XCTAssertEqual(folders.sorted(), languages.sorted())
        let opaqueAlphaModes: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        for language in languages {
            for device in Self.devices {
                let folder = gallery.appendingPathComponent(language).appendingPathComponent(device.name)
                let cards = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                    .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                XCTAssertEqual(cards.map { $0.deletingPathExtension().lastPathComponent }, device.cards, folder.path)
                for card in cards {
                    let name = "\(language) \(device.name) \(card.lastPathComponent)"
                    let source = try XCTUnwrap(CGImageSourceCreateWithURL(card as CFURL, nil), name)
                    XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg", name)
                    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), name)
                    XCTAssertEqual(image.width, device.width, name)
                    XCTAssertEqual(image.height, device.height, name)
                    XCTAssertTrue(opaqueAlphaModes.contains(image.alphaInfo), name)
                }
            }
        }
    }
}
