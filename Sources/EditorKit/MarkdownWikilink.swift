import Foundation
import MarkdownCore
import PlatformKit
import UniformTypeIdentifiers

/// A link by name: `[[travel/Budget#Food]]` leads to the part "Food" of the page
/// "Budget". It says neither where the page is nor which extension it has.
public struct MarkdownWikilink: Equatable, Sendable {
    /// The folders that are named, and the page. Empty in `[[#Food]]`, a part of the same page.
    public let path: [String]
    /// The heading as ``MarkdownHeadingAnchor`` finds it, such as `#food`.
    public let heading: String?
    /// The heading as it is written behind the page, or nothing.
    let writtenHeading: String
    private let target: String

    /// `target` is the text between the brackets without a label.
    public init?(target: String) {
        self.init(target: target, mark: target.firstIndex(of: "#"))
    }

    /// `mark` is the character that ends the name of the page.
    private init?(target: String, mark: String.Index?) {
        self.target = target
        var page = target[...], part: String?
        if let mark {
            // `[[Page#Part#Smaller part]]` names the headings on the way.
            let last = target[mark...].split(separator: "#").last?.trimmingCharacters(in: .whitespaces) ?? ""
            // The name of the page can end with the character: `[[C#]]`.
            if !last.isEmpty {
                part = last
                page = target[..<mark]
            }
        }
        heading = part.map { "#" + MarkdownHeadingSlug.anchorSlug(for: $0) }
        writtenHeading = String(target[page.endIndex...])
        let name = page.trimmingCharacters(in: .whitespaces)
        path = name.isEmpty
            ? []
            : name.split(separator: "/", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0 != "." }
        // An address on the web and an absolute path have a part without a name.
        guard !path.contains(""), path.last != "..", !(path.isEmpty && heading == nil),
              path.drop(while: { $0 == ".." }).allSatisfy({ $0 != ".." }) else { return nil }
    }

    /// The link at a character of the source. `nestedLinks` are the links inside
    /// other formatting, if they are known already.
    public init?(in document: ParsedMarkdown, at location: Int, nestedLinks: [MarkdownSpan]? = nil) {
        func target(in spans: [MarkdownSpan]) -> String? {
            for span in spans where NSLocationInRange(location, span.sourceRange) {
                if case .wikilink(let target, _) = span.kind { return target }
            }
            return nil
        }
        let found = target(in: document.spans) ?? target(
            in: nestedLinks ?? MarkdownParser().nestedLinkSpans(document.source, blocks: document.blocks)
        )
        guard let found else { return nil }
        self.init(target: found)
    }

    /// What the link can mean, the first page that exists counts. `[[Issue #12]]` can be
    /// a page, or a part of the page "Issue", and `[[Issue #12#Cause]]` a part of the page
    /// "Issue #12". A note whose title has a colon or a slash got a file name without it.
    public var readings: [Self] {
        guard !path.isEmpty else { return [self] }
        let page = Self(target: target, mark: nil)
        let parts = target.indices.reversed().filter { target[$0] == "#" }.map { Self(target: target, mark: $0) }
        let title = Self(target: MarkdownFileNameSanitizer.component(target), mark: nil)
        return ([page] + parts + [title]).compactMap(\.self).reduce(into: []) { readings, reading in
            if !readings.contains(where: { $0.path == reading.path && $0.heading == reading.heading }) {
                readings.append(reading)
            }
        }
    }

    /// A picture, a recording or a PDF that is missing is not a page to be written.
    /// `Node.js` and `Version 2.1` are names of pages.
    public var namesAttachment: Bool {
        guard let name = path.last, let type = UTType(filenameExtension: (name as NSString).pathExtension)
        else { return false }
        return [.image, .audiovisualContent, .pdf, .archive].contains { type.conforms(to: $0) }
    }

    /// The documents beside `document` that the link can mean, the most likely one first.
    public func documents(beside document: URL) -> [URL] {
        guard let file = file(beside: document) else { return [] }
        let name = file.lastPathComponent, folder = file.deletingLastPathComponent()
        return MarkdownFileTypes.isDocument(name: name)
            ? [file]
            : MarkdownFileTypes.orderedExtensions.map {
                folder.appendingPathComponent("\(name).\($0)", isDirectory: false)
            }
    }

    /// The file beside `document` that has the name of the link, such as a picture.
    public func file(beside document: URL) -> URL? {
        guard let name = path.last else { return nil }
        return path.dropLast().reduce(document.deletingLastPathComponent().standardizedFileURL) {
            $1 == ".." ? $0.deletingLastPathComponent() : $0.appendingPathComponent($1, isDirectory: true)
        }.appendingPathComponent(name, isDirectory: false)
    }
}

/// The documents of a folder as the pages that links by name lead to. A path has
/// the names on the way from the folder to the document.
public struct MarkdownWikilinkPages: Sendable {
    private struct Page: Sendable {
        let path: [String]
        let folders: [String]
        let extensionRank: Int
    }

    private var pages: [String: [Page]] = [:]
    /// The names of the folders as the disk has them.
    private var folders: [[String]: [String]] = [:]

    /// The folders of the documents are known. `folders` can add empty ones.
    public init(_ documents: some Sequence<[String]>, folders: some Sequence<[String]> = [[String]]()) {
        for path in documents {
            guard let file = path.last else { continue }
            let name = file as NSString
            let rank = MarkdownFileTypes.orderedExtensions.firstIndex(of: name.pathExtension.lowercased())
            let page = Page(path: path, folders: path.dropLast().map(Self.folded), extensionRank: rank ?? .max)
            pages[Self.folded(rank == nil ? file : name.deletingPathExtension), default: []].append(page)
            for count in page.folders.indices.reversed() {
                // The folders above it came with the document that brought this one.
                let known = self.folders.updateValue(Array(path[...count]), forKey: Array(page.folders[...count]))
                if known != nil { break }
            }
        }
        for folder in folders { self.folders[folder.map(Self.folded)] = folder }
    }

    /// The page that `link` means in a document of the folder `directory`: beside the
    /// document, then from the top, then anywhere. Of several, the nearest one.
    public func page(for link: MarkdownWikilink, from directory: [String]) -> [String]? {
        guard let name = link.path.last else { return nil }
        let here = directory.map(Self.folded), folders = link.path.dropLast().map(Self.folded)
        let ascents = folders.prefix { $0 == ".." }.count
        guard ascents <= here.count else { return nil }
        let beside = here.dropLast(ascents) + folders.dropFirst(ascents)

        func rank(_ page: Page) -> (Int, Int, Int, Int, String)? {
            let place: Int
            if page.folders[...] == beside {
                place = 0
            } else if ascents > 0 {
                return nil
            } else if page.folders == folders {
                place = 1
            } else if page.folders.suffix(folders.count) == folders[...] {
                place = 2
            } else {
                return nil
            }
            let shared = zip(page.folders, here).prefix { $0 == $1 }.count
            let distance = page.folders.count + here.count - 2 * shared
            // A disk can tell `Plan` and `plan` apart.
            let isExact = page.path.last?.hasPrefix(name) == true
            return (place, distance, isExact ? 0 : 1, page.extensionRank, page.path.joined(separator: "/"))
        }
        return candidates(named: name).compactMap { page in rank(page).map { (page, $0) } }
            .min { $0.1 < $1.1 }?.0.path
    }

    /// Where the page is made that `link` names and nobody has written: beside the
    /// document, or in the folder at the top that the link names. `hasFolder` is asked
    /// about folders without a document.
    public func newPage(
        for link: MarkdownWikilink, from directory: [String], hasFolder: ([String]) -> Bool = { _ in false }
    ) -> [String]? {
        guard !link.namesAttachment else { return nil }
        let ascents = link.path.prefix { $0 == ".." }.count
        let names = link.path.dropFirst(ascents).map(MarkdownFileNameSanitizer.component)
        guard ascents <= directory.count, let name = names.last, !names.contains("") else { return nil }
        let file = MarkdownFileTypes.isDocument(name: name) ? name : name + ".md"
        let named = names.dropLast(), beside = directory.dropLast(ascents) + named
        func folder(_ path: [String]) -> [String]? {
            folders[path.map(Self.folded)] ?? (hasFolder(path) ? path : nil)
        }
        if ascents == 0, !named.isEmpty, folder(Array(beside)) == nil, let top = folder(Array(named)) {
            return top + [file]
        }
        return spelledAsKnown(beside) + [file]
    }

    /// `travel` does not become a second folder beside `Travel`.
    private func spelledAsKnown(_ path: some Collection<String>) -> [String] {
        for count in (0...path.count).reversed() {
            if let known = folders[path.prefix(count).map(Self.folded)] { return known + path.dropFirst(count) }
        }
        return Array(path)
    }

    private func candidates(named name: String) -> [Page] {
        // A note with the title "Budget: May" has the file name "Budget May".
        let fileName = MarkdownFileNameSanitizer.component(name)
        let all = pages[Self.folded(name)] ?? pages[Self.folded(fileName)] ?? []
        guard MarkdownFileTypes.isDocument(name: name) else { return all }
        let written = Self.folded(name)
        return all + (pages[Self.folded((name as NSString).deletingPathExtension)] ?? []).filter {
            $0.path.last.map(Self.folded) == written
        }
    }

    /// Capital letters do not matter, and neither does the way an accent is stored.
    private static func folded(_ name: String) -> String {
        let name = name.lowercased()
        return name.utf8.allSatisfy { $0 < 0x80 } ? name : name.precomposedStringWithCanonicalMapping
    }
}
