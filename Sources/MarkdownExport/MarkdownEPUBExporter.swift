import Foundation
import MarkdownCore
import MarkdownRender

/// Packages a Markdown source string as an EPUB 3 file (`.epub`).
///
/// An EPUB is a ZIP container of XHTML content documents plus packaging
/// metadata. This exporter reuses the editor's semantic HTML exporter for the
/// content body — `MarkdownHTMLExporter.htmlBody` produces the same markup the
/// HTML/print paths emit — then wraps it as a well-formed XHTML content
/// document and assembles the required EPUB structure:
///
/// ```
/// mimetype                 (first entry, stored, exactly "application/epub+zip")
/// META-INF/container.xml   (points readers at the OPF package document)
/// OEBPS/content.opf        (package: metadata, manifest, spine)
/// OEBPS/nav.xhtml          (EPUB 3 navigation document; ToC from headings)
/// OEBPS/content.xhtml      (the wrapped body)
/// OEBPS/style.css          (minimal base stylesheet)
/// ```
///
/// The HTML exporter targets HTML5 (unclosed void elements such as `<br>` /
/// `<hr>` / `<img>`, bare boolean attributes such as `disabled`). EPUB content
/// documents must be XML-parseable, so the body passes through
/// `XHTMLWellFormedness.normalize` before embedding — see that type for the
/// exact transforms. The Markdown-to-HTML conversion itself is never
/// reimplemented here.
///
/// Lives in `MarkdownExport` (Foundation-only) so both the macOS Export menu
/// and the iOS Share flow drive the same generator.
public enum MarkdownEPUBExporter {
    /// Builds an EPUB for `source`, titled `title` (falling back to a heading
    /// heuristic, then "Untitled"). Returns `nil` for empty source.
    ///
    /// `@MainActor` because the math pre-render runs through JavaScriptCore and
    /// the Mermaid image provider drives a main-actor renderer (an offscreen
    /// WebKit render on macOS, a cache read on iOS); the macOS save-panel
    /// completion and the iOS share flow both call it on the main actor already.
    /// `async` because the pure-CPU body build and the image-bundling / packaging
    /// / zip stages run off the main actor via `Task.detached`, hopping back to
    /// the main actor only for the math and Mermaid steps that must stay on it.
    ///
    /// `mermaidImageProvider` returns the rendered PNG bytes for a diagram's
    /// source, or `nil` to leave it as a source block. It is `async` because
    /// macOS renders each diagram through an offscreen WebKit view at export time.
    @MainActor
    public static func epubData(
        from source: String,
        title: String?,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        readImage: @escaping @Sendable (URL) -> Data? = { try? Data(contentsOf: $0) },
        mermaidImageProvider: ((String) async -> Data?)? = nil
    ) async -> Data? {
        guard !source.isEmpty else { return nil }

        let resolvedTitle = resolvedTitle(explicit: title, source: source)
        // A stable, syntactically valid URN identifier. EPUB only requires the
        // package identifier be unique; a random UUID satisfies that without
        // leaking document content.
        let bookID = "urn:uuid:\(UUID().uuidString.lowercased())"
        // dc:date / dcterms:modified want a fixed-format UTC timestamp; the
        // archive itself stores a constant 1980 mod-time, so the OPF carries
        // the only real date.
        let modified = iso8601UTC(Date())

        // Strip XML-1.0-illegal control characters that a file-loaded source can
        // carry (file load does not run the paste-time control stripping); they
        // would otherwise make content.xhtml not well-formed and an EPUB reader /
        // epubcheck reject it. The body build is pure CPU, so it runs off the
        // main actor.
        let (bodyHTML, language) = await Task.detached(priority: .userInitiated) {
            let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
            let body = XMLTextSanitizer.removingXMLIllegalControls(
                MarkdownHTMLExporter.htmlBody(from: source, parsed: parsed, syntaxOptions: syntaxOptions)
            )
            // The package must name a language. "und" says it is not known.
            return (body, MarkdownDocumentLanguage.tag(for: parsed) ?? "und")
        }.value
        // Pre-render math to inline SVG (offline, via the shared JavaScriptCore
        // MathJax path) so equations render in a reader, which runs no CDN
        // script; a failed render falls back to the source markup. JavaScriptCore
        // is main-actor confined, so this stays on the main actor.
        let mathHTML = MarkdownExportMathPreRenderer.substitutingMath(
            in: bodyHTML,
            source: source,
            syntaxOptions: syntaxOptions
        )
        // Substitute Mermaid diagrams with bundled PNG images when a provider
        // supplies their rendered bitmaps; otherwise they stay as source blocks.
        // Kept on the main actor because the provider drives a main-actor
        // renderer (an offscreen WebKit render on macOS).
        var diagramImages: [MarkdownEPUBImageBundler.BundledImage] = []
        var workingBody = mathHTML
        if let mermaidImageProvider {
            let mermaid = await MarkdownEPUBImageBundler.substitutingMermaid(
                bodyHTML: mathHTML, source: source, syntaxOptions: syntaxOptions,
                diagramImageProvider: mermaidImageProvider
            )
            workingBody = mermaid.html
            diagramImages = mermaid.images
        }
        // Image bundling (disk reads + base64), well-formedness normalization,
        // navigation/package assembly, and the ZIP build are pure CPU/IO, so the
        // whole tail runs off the main actor.
        let imageRootURL = MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL)
        return await Task.detached(priority: .userInitiated) {
            // Pull the document's local images into the package and rewrite their
            // references to package-relative paths, before well-formedness
            // normalization, so the book renders them instead of broken links.
            let bundled = MarkdownEPUBImageBundler.bundle(
                bodyHTML: workingBody,
                imageBaseURL: imageBaseURL,
                imageRootURL: imageRootURL,
                readImage: readImage
            )
            let cover = MarkdownEPUBImageBundler.coverImage(
                source: source,
                imageBaseURL: imageBaseURL,
                imageRootURL: imageRootURL,
                readImage: readImage
            )
            let contentImages = diagramImages + bundled.images
            let contentXHTML = contentDocument(
                title: resolvedTitle,
                language: language,
                body: XHTMLWellFormedness.normalize(bundled.html)
            )

            let headings = MarkdownEPUBNav.headings(from: source, syntaxOptions: syntaxOptions)
            let navXHTML = MarkdownEPUBNav.document(title: resolvedTitle, language: language, headings: headings)

            let opf = packageDocument(
                title: resolvedTitle,
                language: language,
                bookID: bookID,
                modified: modified,
                images: contentImages,
                cover: cover
            )
            let container = containerXML()

            var archive = StoredZipArchive()
            // EPUB rule: `mimetype` MUST be the first entry; StoredZipArchive
            // preserves insertion order, so add it before anything else.
            archive.addFile(path: "mimetype", string: "application/epub+zip")
            archive.addFile(path: "META-INF/container.xml", string: container)
            archive.addFile(path: "OEBPS/content.opf", string: opf)
            archive.addFile(path: "OEBPS/nav.xhtml", string: navXHTML)
            archive.addFile(path: "OEBPS/content.xhtml", string: contentXHTML)
            archive.addFile(path: "OEBPS/style.css", string: baseCSS + (contentXHTML.contains(" dir=\"rtl\"")
                    ? rightToLeftCSS
                    : ""))
            // Bundled images (document images + diagram PNGs) last (mimetype must
            // stay the first entry).
            for image in contentImages {
                archive.addFile(path: "OEBPS/\(image.packagePath)", data: image.data)
            }
            if let cover {
                archive.addFile(path: "OEBPS/\(cover.packagePath)", data: cover.data)
            }
            return archive.archiveData()
        }.value
    }

    // MARK: - Title

    private static func resolvedTitle(explicit: String?, source: String) -> String {
        if let explicit, !explicit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return explicit
        }
        if let suggested = MarkdownDocumentTitleHeuristic.suggestedTitle(from: source) {
            return suggested
        }
        return "Untitled"
    }

    // MARK: - container.xml

    private static func containerXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """
    }

    // MARK: - content.opf

    /// The OPF package document: Dublin Core metadata, a manifest listing every
    /// resource (with the nav document flagged `properties="nav"`), and a spine
    /// giving the single content document its reading order.
    private static func packageDocument(
        title: String, language: String, bookID: String, modified: String,
        images: [MarkdownEPUBImageBundler.BundledImage] = [],
        cover: MarkdownEPUBImageBundler.BundledImage? = nil
    ) -> String {
        let escapedTitle = escapeXML(title)
        let escapedID = escapeXML(bookID)
        let imageManifest = images.isEmpty
            ? ""
            : "\n" + images.map {
                "    <item id=\"\($0.manifestID)\" href=\"\($0.packagePath)\" media-type=\"\($0.mediaType)\"/>"
            }.joined(separator: "\n")
        // The cover image is flagged `properties="cover-image"` (EPUB 3); the
        // legacy `<meta name="cover">` lets older readers find it too.
        let coverManifest = cover.map {
            "\n    <item id=\"\($0.manifestID)\" href=\"\($0.packagePath)\" media-type=\"\($0.mediaType)\" properties=\"cover-image\"/>"
        } ?? ""
        // Readers turn the pages of a book in a right-to-left language the other way.
        let turnsRightToLeft = Locale.Language(identifier: language).characterDirection == .rightToLeft
        let progression = turnsRightToLeft ? " page-progression-direction=\"rtl\"" : ""
        let coverMeta = cover != nil ? "\n    <meta name=\"cover\" content=\"cover-image\"/>" : ""
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id" xml:lang="\(language)">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="book-id">\(escapedID)</dc:identifier>
            <dc:title>\(escapedTitle)</dc:title>
            <dc:language>\(language)</dc:language>
            <meta property="dcterms:modified">\(modified)</meta>\(coverMeta)
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="content" href="content.xhtml" media-type="application/xhtml+xml"/>
            <item id="style" href="style.css" media-type="text/css"/>\(imageManifest)\(coverManifest)
          </manifest>
          <spine\(progression)>
            <itemref idref="content"/>
          </spine>
        </package>
        """
    }

    // MARK: - content.xhtml

    /// Wraps the (already well-formed) body markup in an XHTML5 content document
    /// linked to the shared stylesheet.
    private static func contentDocument(title: String, language: String, body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="\(language)" lang="\(language)">
        <head>
        <meta charset="utf-8"/>
        <title>\(escapeXML(title))</title>
        <link rel="stylesheet" type="text/css" href="style.css"/>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    // MARK: - Helpers

    private static func iso8601UTC(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter.string(from: date)
    }

    private static let baseCSS = """
    html { font-family: -apple-system, "Helvetica Neue", Arial, sans-serif; line-height: 1.5; }
    body { margin: 1em; }
    pre { white-space: pre-wrap; overflow-wrap: break-word; }
    code { font-family: ui-monospace, "SF Mono", Menlo, monospace; }
    img { max-width: 100%; height: auto; }
    table { border-collapse: collapse; }
    th, td { border: 1px solid #999; padding: 0.25em 0.5em; }
    blockquote { margin-left: 0; padding-left: 1em; border-left: 3px solid #ccc; }
    \(MarkdownHTMLExporter.mathCSS)
    """

    /// Only for a book that needs it, because older readers ignore these properties.
    private static let rightToLeftCSS = """

    blockquote { margin: 1em 0; padding: 0; border: 0; padding-inline-start: 1em; border-inline-start: 3px solid #ccc; }
    pre { direction: ltr; }
    table[dir="rtl"] { margin-left: auto; }
    """
}

/// XML escaping for EPUB metadata and content-document text nodes. Escapes the
/// five XML-significant characters; unlike the HTML exporter's `escapeHTML`, it
/// also escapes `"` and `'` so the same routine is safe in attribute values.
func escapeXML(_ string: String) -> String {
    var result = ""
    result.reserveCapacity(string.count)
    for character in XMLTextSanitizer.removingXMLIllegalControls(string) {
        switch character {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        case "'": result += "&apos;"
        default: result.append(character)
        }
    }
    return result
}
