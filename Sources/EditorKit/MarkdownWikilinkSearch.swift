import Foundation
import MarkdownCore

/// A page or a heading that is offered while a link is written.
public struct MarkdownWikilinkSuggestion: Equatable, Sendable {
    public let title: String
    /// The names of the folders of a page. Empty at the top, and for a heading.
    public let folders: [String]
    /// The level of a heading. Nil for a page.
    public let headingLevel: Int?
    /// What is written between the brackets.
    public let text: String
}

/// The documents of a folder, to be found by a part of their name. Capital letters and
/// accents do not matter.
public struct MarkdownWikilinkSearch: Sendable {
    private struct Entry: Sendable {
        let path: [String]
        /// The folded path without the extension, and in it the name.
        let key: Range<Int>, name: Range<Int>
    }

    /// How well a name matches, the best first.
    private enum Fit: Int, CaseIterable { case whole, start, word, inside }

    private let pages: MarkdownWikilinkPages
    private let entries: [Entry]
    /// The keys of all documents one after the other. Comparing the bytes in one place
    /// takes a tenth of the time that it takes to search as many strings.
    private let keys: [UInt8]

    public init(_ paths: [[String]]) {
        pages = MarkdownWikilinkPages(paths)
        var keys: [UInt8] = [], entries: [Entry] = []
        entries.reserveCapacity(paths.count)
        for path in paths {
            guard let file = path.last, MarkdownWikilinkDraft.isName(file) else { continue }
            let start = keys.count
            for folder in path.dropLast() { keys += Self.folded(folder) + [Self.slash] }
            let name = keys.count
            keys += Self.folded((file as NSString).deletingPathExtension)
            entries.append(Entry(path: path, key: start..<keys.count, name: name..<keys.count))
        }
        self.keys = keys
        self.entries = keys.withUnsafeBufferPointer { keys in
            entries.sorted { Self.isOrdered(keys[$0.name], before: keys[$1.name], $0.path.count < $1.path.count) }
        }
    }

    /// The page that a link means, for the headings of that page.
    public func page(for link: MarkdownWikilink, from directory: [String]) -> [String]? {
        pages.page(for: link, from: directory)
    }

    /// The documents whose name has `query`, seen from a document of `directory`. Names
    /// that start with it come first, then names in which a word does. Among equals, the
    /// `recent` ones come first and then those of the same folder.
    public func suggestions(
        for query: String, from directory: [String], excluding document: [String]? = nil,
        recent: [[String]] = [], limit: Int = 50
    ) -> [MarkdownWikilinkSuggestion] {
        guard limit > 0 else { return [] }
        let query = Self.folded(query), namesFolder = query.contains(Self.slash)
        // For each fit: those opened last, those of the same folder, and the others.
        var found = Array(repeating: [[Int]](repeating: [], count: 3), count: Fit.allCases.count)
        let recentRank = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        keys.withUnsafeBufferPointer { keys in
            for (index, entry) in entries.enumerated() {
                guard let fit = Self.fit(of: query, in: keys[namesFolder ? entry.key : entry.name]),
                      entry.path != document else { continue }
                let group = !recentRank.isEmpty && recentRank[entry.path] != nil
                    ? 0
                    : entry.path.dropLast() == directory[...] ? 1 : 2
                guard group == 0 || found[fit.rawValue][group].count < limit else { continue }
                found[fit.rawValue][group].append(index)
            }
        }
        for fit in found.indices {
            found[fit][0].sort { recentRank[entries[$0].path] ?? 0 < recentRank[entries[$1].path] ?? 0 }
        }
        return found.joined().joined().prefix(limit).compactMap { index in
            let path = entries[index].path
            guard let text = pages.text(linkingTo: path, from: directory) else { return nil }
            let title = text.split(separator: "/").last.map(String.init) ?? text
            return MarkdownWikilinkSuggestion(
                title: title, folders: Array(path.dropLast()), headingLevel: nil, text: text
            )
        }
    }

    /// The headings of a document that a link can name. Of two with the same words, the
    /// link leads to the first.
    public static func headings(in document: ParsedMarkdown, matching query: String) -> [MarkdownWikilinkSuggestion] {
        let query = folded(query)
        var assigned: Set<String> = []
        return MarkdownOutline.items(for: document.source).compactMap { item in
            let slug = MarkdownHeadingSlug.uniqueAnchorSlug(forHeadingText: item.title, assigned: &assigned)
            guard slug == MarkdownHeadingSlug.anchorSlug(for: item.title), !item.title.isEmpty else { return nil }
            guard query.isEmpty || folded(item.title).withUnsafeBufferPointer({ fit(of: query, in: $0[...]) }) != nil
            else { return nil }
            // These characters are not part of an anchor either.
            let text = item.title.filter { !"[]|#".contains($0) }
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return MarkdownWikilinkSuggestion(title: item.title, folders: [], headingLevel: item.level, text: text)
        }
    }

    private static let slash = UInt8(ascii: "/")

    private static func folded(_ text: String) -> [UInt8] {
        if text.utf8.allSatisfy({ $0 < 0x80 }) {
            return text.utf8.map { (0x41...0x5A).contains($0) ? $0 | 0x20 : $0 }
        }
        return Array(text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
        ).utf8)
    }

    private static func fit(of query: [UInt8], in name: Slice<UnsafeBufferPointer<UInt8>>) -> Fit? {
        guard !query.isEmpty else { return .start }
        guard name.count >= query.count, let base = name.base.baseAddress else { return nil }
        // Search only the bytes of this name, never the next entry in the index.
        let begin = base + name.startIndex, end = base + name.endIndex
        return query.withUnsafeBufferPointer { bytes in
            guard let needle = bytes.baseAddress else { return nil }
            var next = begin
            var best: Fit?
            while let match = memmem(next, end - next, needle, bytes.count) {
                let start = UnsafePointer(match.assumingMemoryBound(to: UInt8.self))
                if start == begin { return query.count == name.count ? .whole : .start }
                if !isInWord(start[-1]) { return .word }
                best = .inside
                // Overlapping occurrences can have different word boundaries.
                next = start + 1
            }
            return best
        }
    }

    /// Letters beyond ASCII count as parts of a word.
    private static func isInWord(_ byte: UInt8) -> Bool {
        byte >= 0x80 || (0x30...0x39).contains(byte) || (0x61...0x7A).contains(byte)
    }

    /// By name, and `Day 2` before `Day 10`.
    private static func isOrdered(
        _ first: Slice<UnsafeBufferPointer<UInt8>>, before second: Slice<UnsafeBufferPointer<UInt8>>,
        _ fallback: @autoclosure () -> Bool
    ) -> Bool {
        var (a, b) = (first, second)
        func number(_ text: inout Slice<UnsafeBufferPointer<UInt8>>) -> Slice<UnsafeBufferPointer<UInt8>> {
            let digits = text.prefix { (0x30...0x39).contains($0) }
            text = text[digits.endIndex...]
            return digits.drop { $0 == 0x30 }
        }
        while let x = a.first, let y = b.first {
            if (0x30...0x39).contains(x), (0x30...0x39).contains(y) {
                let (m, n) = (number(&a), number(&b))
                if m.count != n.count { return m.count < n.count }
                if !m.elementsEqual(n) { return m.lexicographicallyPrecedes(n) }
            } else {
                if x != y { return x < y }
                a = a.dropFirst()
                b = b.dropFirst()
            }
        }
        return a.isEmpty == b.isEmpty ? fallback() : a.isEmpty
    }
}

extension MarkdownWikilinkPages {
    /// The shortest text between brackets that means the page at `path` in a document of
    /// `directory`: its name, and as many folders as are needed to tell it from others.
    public func text(linkingTo path: [String], from directory: [String]) -> String? {
        guard let file = path.last else { return nil }
        let folders = path.dropLast(), name = (file as NSString).deletingPathExtension
        func text(_ place: some Sequence<String>) -> String? {
            [name, file].lazy.map { (Array(place) + [$0]).joined(separator: "/") }.first {
                guard MarkdownWikilinkDraft.isName($0), let link = MarkdownWikilink(target: $0) else { return false }
                for reading in link.readings {
                    if let found = page(for: reading, from: directory) {
                        return reading.heading == nil && found == path
                    }
                }
                return false
            }
        }
        for count in 0...folders.count {
            if let text = text(folders.suffix(count)) { return text }
        }
        let shared = zip(folders, directory).prefix { $0 == $1 }.count
        return text(Array(repeating: "..", count: directory.count - shared) + folders.dropFirst(shared))
    }
}
