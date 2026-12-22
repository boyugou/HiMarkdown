import CoreGraphics
import Foundation

/// Converts Hi Markdown source to a Word `.docx` (Office Open XML / ECMA-376)
/// document by walking the parsed block model directly and emitting native Word
/// constructs — heading styles, real bullet/number lists (`w:numPr`), tables
/// (`w:tbl`), code paragraphs, and hyperlinks.
///
/// Walking the block model (rather than serializing the editor's rendered
/// attributed string) is what keeps non-standard dialect constructs — wikilinks,
/// hashtags, `==highlight==`, alert callouts, footnotes, inline/block math,
/// Mermaid, ruby, definition lists, the ToC directive — visible in the export
/// instead of leaking their raw markup. Block-level math and Mermaid diagrams,
/// which Word cannot render, degrade to a monospace code paragraph carrying the
/// source rather than crashing.
///
/// The output is a minimal valid OOXML package zipped with `StoredZipArchive`.
/// Parts: `[Content_Types].xml`, `_rels/.rels`, `word/_rels/document.xml.rels`,
/// `word/document.xml`, `word/numbering.xml`, `word/styles.xml`. Hyperlinks and
/// embedded local images add relationship entries to `document.xml.rels` and,
/// for images, a `word/media/*` part plus a content-type override.
enum MarkdownDOCXExporter {
    struct OrderedListInstance {
        let start: Int
        let level: Int
        let delimiter: unichar
    }

    /// Caps recursive block re-entry (alert bodies and blockquotes re-walk their
    /// inner source); past this the inner source is emitted as a single escaped
    /// paragraph so deeply nested input cannot overflow the stack.
    static let maxNestingDepth = 100

    static func docxData(
        from source: String,
        width: CGFloat = 720,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil
    ) -> Data? {
        guard !source.isEmpty else { return nil }
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        let builder = DocumentBuilder(parsed: parsed, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL)
        let documentXML = applyingWritingDirection(to: builder.buildDocumentXML())
        return package(
            documentBody: documentXML,
            relationships: builder.relationships,
            media: builder.media,
            orderedListInstances: builder.orderedListInstances
        )
    }

    /// A relationship recorded in `word/_rels/document.xml.rels`. Hyperlinks point
    /// at an external target; images point at a packaged `word/media/*` part.
    struct Relationship {
        let id: String
        let type: String
        let target: String
        /// `External` for hyperlinks; `nil` for internal (image) targets.
        let mode: String?
    }

    /// A binary image part embedded under `word/media/`.
    struct MediaPart {
        let path: String
        let data: Data
        /// MIME content type registered as a `[Content_Types].xml` override.
        let contentType: String
    }
}
