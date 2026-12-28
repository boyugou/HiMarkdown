import CoreGraphics
import EditorKit
import Foundation
import MarkdownCore

/// Makes the PDF file of a document from a web view. Both apps use it; they only
/// differ in how they print the view.
@MainActor
public struct PDFComposer {
    /// Loads the document as it was exported, ready to be printed.
    public let load: () async throws -> Void
    /// Runs the body of a JavaScript function in the loaded document, always in the
    /// same content world, and returns its result.
    public let run: (_ script: String, _ arguments: [String: Any]) async throws -> Any?
    /// Prints the document as it is now.
    public let printPages: () async throws -> CGPDFDocument

    public init(
        load: @escaping () async throws -> Void,
        run: @escaping (_ script: String, _ arguments: [String: Any]) async throws -> Any?,
        printPages: @escaping () async throws -> CGPDFDocument
    ) {
        self.load = load
        self.run = run
        self.printPages = printPages
    }

    public func data(
        source: String, parsed: ParsedMarkdown, title: String, setup: PDFPageSetup
    ) async throws -> Data {
        func prepare() async throws {
            try await load()
            if setup.startsHeadingsOnNewPage { _ = try await run(PDFLayoutScripts.breakBeforeHeadings, [:]) }
        }
        try await prepare()
        var navigation = PDFNavigation()
        do {
            navigation = try await measure(headingTitles: Self.headingTitles(source: source, parsed: parsed))
        } catch {
            // Without its links the document is still worth having, but the
            // colors of a measurement that failed must not be in it.
            try await prepare()
        }
        return try await PDFFinisher(
            navigation: navigation,
            information: PDFDocumentInformation(source: source, title: title),
            numbersPages: setup.numbersPages,
            bottomMargin: setup.margins.width
        ).data(from: printPages())
    }

    /// Finds the links and headings in the printed layout and divides tables that
    /// are longer than a page.
    private func measure(headingTitles: [String: String]) async throws -> PDFNavigation {
        // Dividing a table moves everything below it, so the next table is measured
        // again. A document with very many long tables does not wait for all of that.
        for round in 1...Self.tableRounds + 1 {
            let includesTables = round <= Self.tableRounds
            let layout = try await PDFLayout(scriptResult: run(
                PDFLayoutScripts.paint, ["titles": headingTitles, "includesTables": includesTables]
            ))
            guard !layout.isEmpty else { return PDFNavigation() }
            let boxes = try await PDFPaintedBoxes(document: printPages())
            _ = try await run(PDFLayoutScripts.clear, [:])
            if var arguments = PDFTableContinuation.arguments(for: layout, in: boxes) {
                arguments["all"] = round == Self.tableRounds
                if try await run(PDFTableContinuation.split, arguments) as? Bool == true { continue }
            }
            return PDFNavigation(layout: layout, boxes: boxes)
        }
        return PDFNavigation()
    }

    private static let tableRounds = 8

    /// The text of each heading by its anchor, the same text as in the outline of the
    /// editor.
    private static func headingTitles(source: String, parsed: ParsedMarkdown) -> [String: String] {
        let source = source as NSString
        var assigned: Set<String> = []
        var titles: [String: String] = [:]
        for block in parsed.blocks {
            guard case .heading = block.kind else { continue }
            let text = source.substring(with: block.contentRange)
            let slug = MarkdownHeadingSlug.uniqueAnchorSlug(forHeadingText: text, assigned: &assigned)
            titles[slug] = MarkdownInlineText.visible(in: text)
        }
        return titles
    }
}
