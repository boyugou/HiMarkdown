import Foundation

/// Keeps local Markdown destinations pointing at the same files when a copy
/// receives a new base directory. Only destination tokens are edited.
public enum MarkdownRelativeReferenceRebaser {
    ///
    /// A link without a file at its old place can mean one at the new place, or an
    /// address on a website that has the document. It stays as it is if `isMissing`
    /// says so.
    public static func rebase(
        _ markdown: String, from originalFile: URL, to newFile: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default, relocatedTarget: ((URL) -> URL?)? = nil,
        isMissing: (URL) -> Bool = { _ in false }
    ) -> String {
        rebase(
            markdown,
            from: originalFile,
            to: newFile,
            syntaxOptions: syntaxOptions,
            mapping: [],
            relocatedTarget: relocatedTarget,
            isMissing: isMissing
        ).text
    }

    /// Maps a selection only if the editor's incoming text matches the operation.
    /// Offsets from unrelated external updates must never be remapped as a copy.
    public static func selectionAfterRebase(
        _ selections: [NSRange], in markdown: String, matching incomingText: String,
        from originalFile: URL, to newFile: URL, syntaxOptions: MarkdownSyntaxOptions
    ) -> [NSRange]? {
        let result = rebase(
            markdown,
            from: originalFile,
            to: newFile,
            syntaxOptions: syntaxOptions,
            mapping: selections,
            relocatedTarget: nil,
            isMissing: { _ in false }
        )
        return result.text.utf8.elementsEqual(incomingText.utf8) ? result.selections : nil
    }

    private static func rebase(
        _ markdown: String, from originalFile: URL, to newFile: URL,
        syntaxOptions: MarkdownSyntaxOptions, mapping selections: [NSRange], relocatedTarget: ((URL) -> URL?)?,
        isMissing: (URL) -> Bool
    ) -> (text: String, selections: [NSRange]) {
        guard originalFile.isFileURL, newFile.isFileURL else { return (markdown, selections) }
        let originalDirectory = originalFile.deletingLastPathComponent().standardizedFileURL
        let newDirectory = newFile.deletingLastPathComponent().standardizedFileURL
        let rawPrefix = relativeComponents(from: originalDirectory, to: newDirectory)
        let encodedPrefix = rawPrefix.map(percentEncodePathComponent)
        guard !rawPrefix.isEmpty || relocatedTarget != nil else { return (markdown, selections) }

        func rebasePath(_ path: String, authored: Substring, percentEncoded: Bool) -> String? {
            let decoded = percentEncoded ? path.removingPercentEncoding ?? path : path
            let originalTarget = originalDirectory.appendingPathComponent(decoded).standardizedFileURL
            if let relocated = relocatedTarget?(originalTarget) {
                let unchangedTarget = newDirectory.appendingPathComponent(decoded).standardizedFileURL
                guard !isSamePlace(unchangedTarget, relocated) else { return nil }
                let components = relativeComponents(from: relocated, to: newDirectory)
                let pathComponents = percentEncoded ? components.map(percentEncodePathComponent) : components
                let path = pathComponents.isEmpty ? "." : pathComponents.joined(separator: "/")
                return decoded.hasSuffix("/") ? path + "/" : path
            }
            guard !rawPrefix.isEmpty, !isMissing(originalTarget) else { return nil }
            // Preserve authored spelling when the target itself did not move.
            let token = percentEncoded ? percentEscapedIfNeeded(authored, path: path) : authored
            let path = prefixedPath(token, prefix: percentEncoded ? encodedPrefix : rawPrefix)
            return withoutDetour(path, in: newDirectory, percentEncoded: percentEncoded)
        }

        func replacement(for rawToken: String, path: String, isImage: Bool) -> String? {
            rewrittenToken(rawToken, isImage: isImage) { authored in
                rebasePath(path, authored: authored, percentEncoded: true)
            }
        }

        let source = markdown as NSString
        var tokens: [NSRange: String] = [:]
        if let root = MarkdownFrontMatter.scalar(forKey: "root-url", in: source), !root.value.hasPrefix("/"),
           let path = rebasePath(root.value, authored: root.value[...], percentEncoded: false) {
            let isQuoted = root.range.location > 0 && (
                source.character(at: root.range.location - 1) == 0x22 || source
                    .character(at: root.range.location - 1) == 0x27
            )
            if !isQuoted, path.contains(" #") || path.contains(": ") {
                let quote = path.contains("\"") ? "'" : "\""
                tokens[root.range] = quote + path + quote
            } else {
                tokens[root.range] = path
            }
        }
        if let cover = MarkdownFrontMatter.scalar(forKey: "cover-image", in: source),
           let path = relativePath(cover.value, isImage: true) {
            tokens[cover.range] = rebasePath(path, authored: cover.value[...], percentEncoded: true)
        }
        let imageTags = htmlImageSources(in: source)
        guard !tokens.isEmpty || !imageTags.isEmpty || source.range(of: "[").location != NSNotFound else {
            return (markdown, selections)
        }
        let parser = MarkdownParser(syntaxOptions: syntaxOptions)
        let document = parser.parse(markdown)
        let opaque = parser.emphasisOpaqueSpans(markdown, blocks: document.blocks) + document.spans
        let literalRanges = opaque.compactMap { span -> NSRange? in
            switch span.kind {
            case .code, .inlineMath: return span.sourceRange
            default: return nil
            }
        }
        let structuralRanges = MarkdownParser.inlineExclusions(in: document.blocks)
            + quotedFenceRanges(in: document.blocks, source: source, parser: parser)
        // The parser discards contained spans during styling. Recover the
        // candidates but accept them in source order so a recognized title or
        // destination cannot be interpreted as another Markdown element.
        let inline = document.spans + parser.parseLinks(markdown) + parser.parseImages(markdown)
        let references = document.blocks.filter { $0.kind == .referenceDefinition }
        let referenceValues = references.compactMap { block -> (line: NSRange, destination: String, range: NSRange)? in
            let line = block.sourceRange
            guard let reference = parser.referenceDefinition(from: source.substring(with: line)) else { return nil }
            let range = NSRange(
                location: line.location + reference.destinationRange.location,
                length: reference.destinationRange.length
            )
            return (line, reference.destination, range)
        }
        let inlineDestinationsAndTitles = inline.compactMap { span -> NSRange? in
            guard let destination = span.linkDestinationRange else { return nil }
            return NSRange(location: destination.location, length: NSMaxRange(span.sourceRange) - destination.location)
        }
        let referenceDestinationsAndTitles = referenceValues.map {
            NSRange(location: $0.range.location, length: NSMaxRange($0.line) - $0.range.location)
        }
        let commentOpenersExcluded = MarkdownRangeOverlapIndex(
            structuralRanges + literalRanges + inlineDestinationsAndTitles + referenceDestinationsAndTitles
        )
        let comments = commentRanges(in: source, markdown: markdown, parser: parser, excluded: commentOpenersExcluded)
        let literalAndCommentRanges = structuralRanges + literalRanges + comments
        let excluded = MarkdownRangeOverlapIndex(literalAndCommentRanges + references.map(\.sourceRange))
        let candidates = inline.filter { $0.linkDestinationRange != nil }.sorted {
            if $0.sourceRange.location == $1.sourceRange.location {
                return $0.sourceRange.length > $1.sourceRange.length
            }
            return $0.sourceRange.location < $1.sourceRange.location
        }
        var enclosing: [MarkdownSpan] = []
        for span in candidates {
            guard let range = span.linkDestinationRange, range.length > 0,
                  !excluded.intersects(span.openingMarkupRange), !excluded.intersects(range) else { continue }
            enclosing.removeAll { NSMaxRange($0.sourceRange) <= span.sourceRange.location }
            guard !enclosing.contains(where: { outer in
                if case .image = outer.kind { return true }
                return NSMaxRange(span.sourceRange) > NSMaxRange(outer.contentRange)
            }) else { continue }
            enclosing.append(span)
            switch span.kind {
            case .link(let destination, _):
                if let path = relativePath(destination) {
                    tokens[range] = replacement(for: source.substring(with: range), path: path, isImage: false)
                }
            case .image(_, let destination, _):
                if let path = relativePath(destination, isImage: true) {
                    tokens[range] = replacement(for: source.substring(with: range), path: path, isImage: true)
                }
            default:
                break
            }
        }
        let excludedReferences = MarkdownRangeOverlapIndex(literalAndCommentRanges)
        for (line, destination, range) in referenceValues {
            guard !excludedReferences.intersects(NSRange(location: line.location, length: 1)),
                  let path = relativePath(destination) else { continue }
            tokens[range] = replacement(for: source.substring(with: range), path: path, isImage: false)
        }
        if !imageTags.isEmpty {
            // Unlike Markdown, a tag also counts in a block of HTML.
            let blocks = document.blocks.filter { $0.kind != .htmlBlock }
            let code = MarkdownParser.inlineExclusions(in: blocks)
                + quotedFenceRanges(in: document.blocks, source: source, parser: parser)
            let excluded = MarkdownRangeOverlapIndex(code + literalRanges + comments)
            for range in imageTags where !excluded.intersects(range) {
                guard let path = relativePath(source.substring(with: range), isImage: true) else { continue }
                tokens[range] = rebasePath(path, authored: path[...], percentEncoded: true)
            }
        }
        guard !tokens.isEmpty else { return (markdown, selections) }
        let result = NSMutableString(string: markdown)
        var lastReplacementStart = source.length
        var mappedSelections = selections
        for (range, replacement) in tokens.sorted(by: { $0.key.location > $1.key.location }) {
            guard NSMaxRange(range) <= lastReplacementStart else { continue }
            if !mappedSelections.isEmpty {
                let previous = source.substring(with: range)
                mappedSelections = mappedSelections.map { selection in
                    let start = mapOffset(selection.location, through: range, from: previous, to: replacement)
                    let end = mapOffset(NSMaxRange(selection), through: range, from: previous, to: replacement)
                    return NSRange(location: start, length: end - start)
                }
            }
            result.replaceCharacters(in: range, with: replacement)
            lastReplacementStart = range.location
        }
        return (result as String, mappedSelections)
    }

    /// The addresses of `<img src="…">`. Other attributes can contain the same words.
    private static func htmlImageSources(in source: NSString) -> [NSRange] {
        guard let regex = MarkdownRegexCache.regex(
            #"<img\b(?:[^<>"']|"[^<>"]*"|'[^<>']*')*?(?<![\w-])src\s*=\s*(?:"([^"\n]*)"|'([^'\n]*)')"#,
            options: [.caseInsensitive]
        ) else { return [] }
        let parser = MarkdownParser()
        return regex.matches(in: source as String, range: NSRange(location: 0, length: source.length))
            .filter { !parser.isEscaped(location: $0.range.location, in: source) }
            .map { $0.range(at: $0.range(at: 1).location == NSNotFound ? 2 : 1) }
    }

    private static func mapOffset(
        _ offset: Int,
        through range: NSRange,
        from previous: String,
        to replacement: String
    ) -> Int {
        guard offset > range.location else { return offset }
        let newLength = replacement.utf16.count
        if offset >= NSMaxRange(range) { return offset + newLength - range.length }
        // Keep a caret inside the unchanged filename or fragment at the same
        // character when the directory portion grows.
        let suffixLength = zip(previous.utf16.reversed(), replacement.utf16.reversed()).prefix { $0 == $1 }.count
        let previousTail = NSMaxRange(range) - offset
        if previousTail <= suffixLength { return range.location + newLength - previousTail }
        return range.location + min(offset - range.location, max(0, newLength - suffixLength))
    }

    private static func relativePath(_ destination: String, isImage: Bool = false) -> String? {
        guard !destination.isEmpty, URL(string: destination)?.scheme == nil else { return nil }
        // The link opener separates headings before decoding. The image
        // resolver uses the entire destination, including any literal #.
        let path = isImage ? destination : String(destination.prefix { $0 != "#" })
        guard !path.isEmpty, !(path.removingPercentEncoding ?? path).hasPrefix("/") else { return nil }
        return path
    }

    private static func rewrittenToken(
        _ token: String, isImage: Bool, transformPath: (Substring) -> String?
    ) -> String? {
        // A destination spanning a quote's soft break includes the next
        // line's quote prefix in source. Keep that unusual token intact.
        guard !token.contains(where: \.isNewline) else { return nil }
        let angled = token.hasPrefix("<") && token.hasSuffix(">")
        let authored = angled ? token.dropFirst().dropLast() : token[...]
        let pathToken = isImage ? authored : authored.prefix { $0 != "#" }
        let suffix = authored.dropFirst(pathToken.count)
        guard let path = transformPath(pathToken) else { return nil }
        let destination = path + suffix
        return angled ? "<" + destination + ">" : destination
    }

    private static func percentEscapedIfNeeded(_ token: Substring, path: String) -> Substring {
        // The resolver treats the entire path literally if any percent escape
        // is invalid. Escape literal % before adding encoded directory names.
        path.removingPercentEncoding == nil ? token.replacingOccurrences(of: "%", with: "%25")[...] : token
    }

    private static func prefixedPath(_ token: Substring, prefix: [String]) -> String {
        var pathToken = token
        var directories = prefix
        // Cancel adjacent ascent/descent only in the generated relative
        // prefix. The remaining filename, escape spelling, and fragment are
        // copied verbatim from the author's token.
        while pathToken.hasPrefix("./") || pathToken.hasPrefix("../") {
            if pathToken.hasPrefix("./") {
                pathToken = pathToken.dropFirst(2)
            } else {
                if let last = directories.last, last != ".." { directories.removeLast() }
                else { directories.append("..") }
                pathToken = pathToken.dropFirst(3)
            }
        }
        return directories.isEmpty ? fromHere(String(pathToken)) : directories.joined(separator: "/") + "/" + pathToken
    }

    /// Nothing, a slash, or a name with a colon would mean something else at the beginning.
    private static func fromHere(_ path: String) -> String {
        let first = path.prefix { $0 != "/" }
        return first.isEmpty || first.contains(":") ? "./" + path : path
    }

    /// In the folder `notes`, `../notes/map.png` is `map.png`. So a document that
    /// moves away and back has the links it had before.
    private static func withoutDetour(_ path: String, in directory: URL, percentEncoded: Bool) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let ascents = parts.prefix { $0 == ".." }.count
        let descent = parts.dropFirst(ascents).dropLast()
        let shared = zip(directory.pathComponents.dropFirst().suffix(ascents), descent).prefix { folder, part in
            folder.utf8.elementsEqual((percentEncoded ? part.removingPercentEncoding ?? part : part).utf8)
        }.count
        guard shared > 0 else { return path }
        let rest = parts.dropFirst(ascents + shared)
        return fromHere((Array(repeating: "..", count: ascents - shared) + rest).joined(separator: "/"))
    }

    private static func quotedFenceRanges(
        in blocks: [MarkdownBlock],
        source: NSString,
        parser: MarkdownParser
    ) -> [NSRange] {
        var result: [NSRange] = []
        var fence: (marker: Character, count: Int)?
        var depth = 0
        var previousEnd = 0
        for block in blocks.filter({ $0.kind == .quote })
            .sorted(by: { $0.sourceRange.location < $1.sourceRange.location }) {
            var inner = block.contentRange
            var quoteDepth = 1
            while let quote = parser.parseBlockquote(line: source.substring(with: inner), lineRange: inner) {
                inner = quote.contentRange
                quoteDepth += 1
            }
            if block.sourceRange.location != previousEnd || quoteDepth < depth { fence = nil }
            previousEnd = NSMaxRange(source.lineRange(for: block.sourceRange))
            let line = source.substring(with: inner)
            if let opener = fence {
                result.append(block.sourceRange)
                if quoteDepth == depth, MarkdownParser.isFenceCloser(line, forOpener: opener) { fence = nil }
            } else if let opener = MarkdownParser.fenceOpener(inLine: line) {
                result.append(block.sourceRange)
                fence = opener
                depth = quoteDepth
            }
        }
        return result
    }

    private static func commentRanges(
        in source: NSString, markdown: String, parser: MarkdownParser, excluded: MarkdownRangeOverlapIndex
    ) -> [NSRange] {
        var result: [NSRange] = []
        var cursor = 0
        while cursor < source.length {
            let opener = source.range(of: "<!--", range: NSRange(location: cursor, length: source.length - cursor))
            guard opener.location != NSNotFound else { break }
            cursor = NSMaxRange(opener)
            guard !excluded.intersects(opener),
                  !parser.isEscaped(location: opener.location, in: markdown) else { continue }
            let closer = source.range(of: "-->", range: NSRange(location: cursor, length: source.length - cursor))
            guard closer.location != NSNotFound else { break }
            cursor = NSMaxRange(closer)
            result.append(NSRange(location: opener.location, length: cursor - opener.location))
        }
        return result
    }

    private static func relativeComponents(from target: URL, to base: URL) -> [String] {
        let destination = names(target)
        let directory = names(base)
        let common = zip(destination, directory).prefix { $0.utf8.elementsEqual($1.utf8) }.count
        return Array(repeating: "..", count: directory.count - common)
            + destination.dropFirst(common)
    }

    private static func isSamePlace(_ url: URL, _ other: URL) -> Bool {
        names(url).elementsEqual(names(other)) { $0.utf8.elementsEqual($1.utf8) }
    }

    /// The names on the way to `url` in one spelling. `/var` and `/private/var` are the same folder.
    /// The system uses the first for what exists, and leaves the second for a place that a file will
    /// get. All files of an app on an iPhone are there.
    private static func names(_ url: URL) -> [String] {
        let names = url.standardizedFileURL.pathComponents
        guard names.count > 2, names[1] == "private", ["var", "tmp", "etc"].contains(names[2]) else { return names }
        return [names[0]] + names.dropFirst(2)
    }

    private static func percentEncodePathComponent(_ component: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return component.addingPercentEncoding(withAllowedCharacters: safe) ?? component
    }
}
