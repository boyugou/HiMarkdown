import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A drawn diagram as a page of a PDF file, sharp at every size.
public final class DiagramPicture: @unchecked Sendable {
    private let page: CGPDFPage
    // The page does not keep its document.
    private let document: CGPDFDocument
    /// In points. The text of the diagram has its intended size at this size.
    public let size: CGSize

    public init?(pdf: Data) {
        guard let provider = CGDataProvider(data: pdf as CFData), let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        let size = page.getBoxRect(.mediaBox).size
        guard size.width > 0, size.height > 0 else { return nil }
        self.document = document
        self.page = page
        self.size = size
    }

    /// Draws upright into a context whose y axis points down.
    func draw(in rect: CGRect, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: rect.width / size.width, y: -rect.height / size.height)
        context.interpolationQuality = .high
        context.drawPDFPage(page)
    }

    /// For formats that hold no vector pictures. A very large diagram gets fewer pixels for a point,
    /// because the memory for them would be several gigabytes.
    public func pngData(pixelsPerPoint: CGFloat, mostPixels: CGFloat = 40_000_000) -> Data? {
        let scale = min(pixelsPerPoint, (mostPixels / (size.width * size.height)).squareRoot())
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        context.drawPDFPage(page)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
