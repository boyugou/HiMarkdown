import Foundation
import MarkdownCore
import PlatformKit

/// Keeps links by name leading to the same pages when documents or folders get another
/// name or place. Only a link that would lead elsewhere, or nowhere, changes.
public struct MarkdownWikilinkMoves: Sendable {
    private let moves: MarkdownFolderMoves
    private let before: MarkdownWikilinkPages
    private let after: MarkdownWikilinkPages

    /// `documents` are the documents of the folder after the moves.
    public init(_ moves: MarkdownFolderMoves, documents: [[String]]) {
        self.moves = moves
        after = MarkdownWikilinkPages(documents)
        before = MarkdownWikilinkPages(documents.compactMap(moves.formerPlace(of:)))
    }

    /// The new text of the document that is at `path` after the moves, or nil if it stays the same.
    public func text(
        _ text: String, ofDocumentAt path: [String], syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> String? {
        guard text.contains("[["), let former = moves.formerPlace(of: path) else { return nil }
        let parser = MarkdownParser(syntaxOptions: syntaxOptions), source = text as NSString
        let here = Array(path.dropLast()), formerly = Array(former.dropLast())
        var known: [String: String?] = [:]
        var changes: [(link: NSRange, target: NSRange, new: String)] = []
        for span in parser.parseWikilinks(text) {
            guard case .wikilink(let target, _) = span.kind else { continue }
            let new = known[target] ?? follow(target, from: here, formerly: formerly)
            known.updateValue(new, forKey: target)
            guard let new else { continue }
            let written = source.range(of: target, options: .literal, range: span.sourceRange)
            changes.append((span.sourceRange, written, new))
        }
        // Most documents end here and are never parsed.
        guard !changes.isEmpty else { return nil }
        let document = parser.parse(text)
        let links = Set((document.spans + parser.nestedLinkSpans(text, blocks: document.blocks)).compactMap { span in
            if case .wikilink = span.kind { span.sourceRange } else { nil }
        })
        changes.removeAll { !links.contains($0.link) }
        guard !changes.isEmpty else { return nil }
        let result = NSMutableString(string: text)
        for change in changes.reversed() { result.replaceCharacters(in: change.target, with: change.new) }
        return result as String
    }

    /// What has to stand between the brackets now, or nil if `target` still leads to its page.
    private func follow(_ target: String, from directory: [String], formerly: [String]) -> String? {
        guard let link = MarkdownWikilink(target: target), !link.path.isEmpty,
              let old = lookUp(link, in: before, from: formerly) else { return nil }
        let page = moves.place(of: old.page)
        func leadsThere(_ target: String) -> Bool {
            guard let link = MarkdownWikilink(target: target),
                  let found = lookUp(link, in: after, from: directory) else { return false }
            return found.page == page && found.reading.heading == old.reading.heading
        }
        guard !leadsThere(target) else { return nil }
        let hasExtension = old.reading.path.last.map(MarkdownFileTypes.isDocument(name:)) == true
        // As many folders as the person has written, then more, then the way from the document.
        let written = min(max(1, old.reading.path.filter { $0 != ".." }.count), page.count)
        let shared = zip(directory, page.dropLast()).prefix { $0 == $1 }.count
        let ways = (written...page.count).map { Array(page.suffix($0)) }
            + [Array(repeating: "..", count: directory.count - shared) + page.dropFirst(shared)]
        for keepsExtension in hasExtension ? [true] : [false, true] {
            for way in ways {
                let path = way.joined(separator: "/").precomposedStringWithCanonicalMapping
                let name = keepsExtension ? path : (path as NSString).deletingPathExtension
                guard !name.contains(where: { "[]|\n".contains($0) }) else { return nil }
                let target = name + old.reading.writtenHeading
                if leadsThere(target) { return target }
            }
        }
        return nil
    }

    private func lookUp(
        _ link: MarkdownWikilink, in pages: MarkdownWikilinkPages, from directory: [String]
    ) -> (page: [String], reading: MarkdownWikilink)? {
        for reading in link.readings {
            if let page = pages.page(for: reading, from: directory) { return (page, reading) }
        }
        return nil
    }
}
