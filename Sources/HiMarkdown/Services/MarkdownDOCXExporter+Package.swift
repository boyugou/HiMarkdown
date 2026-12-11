import Foundation
import MarkdownExport

extension MarkdownDOCXExporter {
    /// Zips the document body and supporting parts into a complete OOXML package.
    /// `documentBody` is the inner XML of `<w:body>` (paragraphs/tables); this
    /// wraps it in the `w:document` envelope and emits the fixed package parts.
    static func package(
        documentBody: String,
        relationships: [Relationship],
        media: [MediaPart],
        orderedListInstances: [OrderedListInstance] = []
    ) -> Data {
        var zip = StoredZipArchive()
        zip.addFile(path: "[Content_Types].xml", string: contentTypesXML(media: media))
        zip.addFile(path: "_rels/.rels", string: rootRelsXML)
        zip.addFile(path: "word/_rels/document.xml.rels", string: documentRelsXML(relationships))
        zip.addFile(path: "word/document.xml", string: documentXML(body: documentBody))
        zip.addFile(path: "word/numbering.xml", string: numberingXML(orderedListInstances: orderedListInstances))
        zip.addFile(path: "word/styles.xml", string: stylesXML)
        for part in media {
            zip.addFile(path: part.path, data: part.data)
        }
        return zip.archiveData()
    }

    private static let xmlDeclaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"

    private static func contentTypesXML(media: [MediaPart]) -> String {
        // Distinct image extensions become `<Default>` entries so Word knows the
        // media-part content type. Other parts are declared via `<Override>`.
        var defaults = """
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>
        """
        var seenExtensions = Set<String>()
        for part in media {
            let ext = (part.path as NSString).pathExtension.lowercased()
            guard !ext.isEmpty, !seenExtensions.contains(ext) else { continue }
            seenExtensions.insert(ext)
            defaults += "<Default Extension=\"\(docxEscapeAttribute(ext))\" ContentType=\"\(docxEscapeAttribute(part.contentType))\"/>"
        }
        return xmlDeclaration + """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        \(defaults)\
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\
        <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>\
        <Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>\
        </Types>
        """
    }

    private static let rootRelsXML = xmlDeclaration + """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
    </Relationships>
    """

    private static func documentRelsXML(_ relationships: [Relationship]) -> String {
        var body = """
        <Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>\
        <Relationship Id="rIdNumbering" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>
        """
        for relationship in relationships {
            let mode = relationship.mode.map { " TargetMode=\"\(docxEscapeAttribute($0))\"" } ?? ""
            body += "<Relationship Id=\"\(docxEscapeAttribute(relationship.id))\" Type=\"\(docxEscapeAttribute(relationship.type))\" Target=\"\(docxEscapeAttribute(relationship.target))\"\(mode)/>"
        }
        return xmlDeclaration + """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        \(body)\
        </Relationships>
        """
    }

    private static func documentXML(body: String) -> String {
        // A4-ish page with one-inch margins. `w:sectPr` closes the single section.
        xmlDeclaration + """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
        <w:body>\
        \(body)\
        <w:sectPr><w:pgSz w:w="11906" w:h="16838"/>\
        <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/>\
        </w:sectPr>\
        </w:body>\
        </w:document>
        """
    }
}
