import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A clipboard raster with an extension determined from its bytes. Preserve
/// supported originals and convert other ImageIO rasters to portable PNG.
public struct MarkdownPastedImage {
    public let data: Data
    public let fileExtension: String
    private let mimeType: String

    public init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier), type.conforms(to: .image),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              (properties[kCGImagePropertyPixelWidth] as? Int ?? 0) > 0,
              (properties[kCGImagePropertyPixelHeight] as? Int ?? 0) > 0 else { return nil }
        if let ext = type.preferredFilenameExtension,
           let mimeType = MarkdownRasterImageMIME.exportSafeMimeType(forExtension: ext) {
            self.data = data
            fileExtension = ext
            self.mimeType = mimeType
            return
        }

        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        self.data = png as Data
        fileExtension = "png"
        mimeType = "image/png"
    }

    public var embeddedDestination: String {
        "data:\(mimeType);base64,\(data.base64EncodedString())"
    }
}
