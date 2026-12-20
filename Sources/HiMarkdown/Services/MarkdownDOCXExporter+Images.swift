import Foundation
import MarkdownExport
import MarkdownRender

extension MarkdownDOCXExporter.DocumentBuilder {
    /// EMUs (English Metric Units) per pixel at 96 DPI: 914400 EMU/inch ÷ 96.
    private static let emuPerPixel = 9525
    /// Cap an embedded image's drawn width so a large raster does not overflow
    /// the page; height scales to keep the aspect ratio. ~6 inches at 96 DPI.
    private static let maxImagePixelWidth = 576

    /// Embeds a readable local image referenced by `destination` as an inline
    /// `w:drawing`, registering the media part and relationship. Returns `nil`
    /// when the destination is not a readable local file or the data is not a
    /// decodable image, so the caller can fall back to alt text. Remote URLs are
    /// intentionally not fetched (offline, deterministic export).
    func embedImage(destination: String, altText: String) -> String? {
        guard let url = localImageURL(for: destination),
              let data = MarkdownExportImageScope.readAsset(at: url) else { return nil }
        // Derive the format from the BYTES, not the file name: a `photo.png`
        // holding JPEG bytes must be stored and declared as image/jpeg, or Word
        // shows a corrupt picture. Falls back to the extension for formats whose
        // signature this does not recognize (e.g. HEIC).
        let ext = detectedImageExtension(from: data, fallback: normalizedImageExtension(url.pathExtension))
        guard let contentType = imageContentType(for: ext) else { return nil }
        guard let embedded = addImageMedia(data: data, fileExtension: ext, contentType: contentType) else { return nil }
        let (widthEMU, heightEMU) = emuSize(for: embedded.size)
        let docPrName = altText.isEmpty ? "image" : altText
        return drawingXML(
            relationshipID: embedded.relationshipID,
            drawingID: embedded.mediaNumber,
            name: docPrName,
            widthEMU: widthEMU,
            heightEMU: heightEMU
        )
    }

    private func localImageURL(for destination: String) -> URL? {
        MarkdownLocalImageResolver.resolve(
            destination: destination,
            imageBaseURL: imageBaseURL,
            rootURL: imageRootURL
        )
    }

    private func normalizedImageExtension(_ ext: String) -> String {
        let lower = ext.lowercased()
        return lower == "jpeg" ? "jpg" : lower
    }

    /// The image format implied by `data`'s signature bytes (png/jpeg/gif/tiff/
    /// bmp/webp), or `fallback` when the signature is unrecognized.
    private func detectedImageExtension(from data: Data, fallback: String) -> String {
        let bytes = [UInt8](data.prefix(16))
        func hasPrefix(_ prefix: [UInt8]) -> Bool {
            prefix.count <= bytes.count && Array(bytes.prefix(prefix.count)) == prefix
        }
        if hasPrefix([0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if hasPrefix([0xFF, 0xD8, 0xFF]) { return "jpg" }
        if hasPrefix([0x47, 0x49, 0x46]) { return "gif" }
        if hasPrefix([0x49, 0x49, 0x2A, 0x00]) || hasPrefix([0x4D, 0x4D, 0x00, 0x2A]) { return "tiff" }
        if hasPrefix([0x42, 0x4D]) { return "bmp" }
        if hasPrefix([0x52, 0x49, 0x46, 0x46]), bytes.count >= 12,
           Array(bytes[8..<12]) == [0x57, 0x45, 0x42, 0x50] { return "webp" }
        return fallback
    }

    private func imageContentType(for ext: String) -> String? {
        MarkdownRasterImageMIME.mimeType(forExtension: ext)
    }

    private func emuSize(for pixelSize: CGSize) -> (width: Int, height: Int) {
        var width = pixelSize.width
        var height = pixelSize.height
        if width > CGFloat(Self.maxImagePixelWidth) {
            let scale = CGFloat(Self.maxImagePixelWidth) / width
            width *= scale
            height *= scale
        }
        return (max(1, Int(width.rounded()) * Self.emuPerPixel), max(1, Int(height.rounded()) * Self.emuPerPixel))
    }

    /// A minimal DrawingML inline picture anchored to the embed relationship.
    private func drawingXML(
        relationshipID: String,
        drawingID: Int,
        name: String,
        widthEMU: Int,
        heightEMU: Int
    ) -> String {
        let safeName = MarkdownDOCXExporter.docxEscapeAttribute(name)
        let safeID = MarkdownDOCXExporter.docxEscapeAttribute(relationshipID)
        // wp:docPr/@id must be document-unique; reuse the per-image media number.
        return """
        <w:r><w:drawing>\
        <wp:inline distT="0" distB="0" distL="0" distR="0" \
        xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">\
        <wp:extent cx="\(widthEMU)" cy="\(heightEMU)"/>\
        <wp:docPr id="\(drawingID)" name="\(safeName)"/>\
        <a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">\
        <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">\
        <pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">\
        <pic:nvPicPr><pic:cNvPr id="\(drawingID)" name="\(safeName)"/><pic:cNvPicPr/></pic:nvPicPr>\
        <pic:blipFill>\
        <a:blip xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" r:embed="\(safeID)"/>\
        <a:stretch><a:fillRect/></a:stretch></pic:blipFill>\
        <pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(widthEMU)" cy="\(heightEMU)"/></a:xfrm>\
        <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>\
        </pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>
        """
    }
}
