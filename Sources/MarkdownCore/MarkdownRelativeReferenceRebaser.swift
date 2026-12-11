import Foundation

/// Keeps local Markdown destinations pointing at the same files when a copy
/// receives a new base directory. Only destination tokens are edited.
public enum MarkdownRelativeReferenceRebaser {
    public static func rebase(
        _ markdown: String, from originalFile: URL, to newFile: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default, relocatedTarget: ((URL) -> URL?)? = nil
    ) -> String {
        rebase(markdown, from: originalFile, to: newFile, syntaxOptions: syntaxOptions,
               mapping: [], relocatedTarget: relocatedTarget).text
    }

    /// Maps a selection only if the editor's incoming text matches the operation.
    /// Offsets from unrelated external updates must never be remapped as a copy.
    public static func selectionAfterRebase(
        _ selections: [NSRange], in markdown: String, matching incomingText: String,
        from originalFile: URL, to newFile: URL, syntaxOptions: MarkdownSyntaxOptions
    ) -> [NSRange]? {
        let result = rebase(markdown, from: originalFile, to: newFile, syntaxOptions: syntaxOptions, mapping: selections, relocatedTarget: nil)
        return result.text.utf8.elementsEqual(incomingText.utf8) ? result.selections : nil
    }

    private static func rebase(
        _ markdown: String, from originalFile: URL, to newFile: URL,
        syntaxOptions: MarkdownSyntaxOptions, mapping selections: [NSRange], relocatedTarget: ((URL) -> URL?)?
    ) -> (text: String, selections: [NSRange]) {
        guard originalFile.isFileURL, newFile.isFileURL else { return (markdown, selections) }
        let originalDirectory = originalFile.deletingLastPathComponent().standardizedFileURL
        let newDirectory = newFile.deletingLastPathComponent().standardizedFileURL
        let prefix = relativeComponents(from: originalDirectory, to: newDirectory)
        guard !prefix.isEmpty || relocatedTarget != nil else { return (markdown, selections) }

        func replacement(for rawToken: String, path: String, isImage: Bool) -> String? {
            let decoded = path.removingPercentEncoding ?? path
            if let relocatedTarget,
               let relocated = relocatedTarget(originalDirectory.appendingPathComponent(decoded).standardizedFileURL) {
                let unchangedTarget = newDirectory.appendingPathComponent(decoded).standardizedFileURL
                guard !unchangedTarget.path.utf8.elementsEqual(relocated.path.utf8) else { return nil }
                let components = relativeComponents(from: relocated, to: newDirectory)
                var newPath = components.isEmpty ? "." : components.joined(separator: "/")
                if decoded.hasSuffix("/") { newPath += "/" }
                return rewrittenToken(rawToken, path: path, prefix: [], isImage: isImage, replacementPath: newPath)
            }
            guard !prefix.isEmpty else { return nil }
            return rewrittenToken(rawToken, path: path, prefix: prefix, isImage: isImage)
        }

        let source = markdown as NSString
        guard source.range(of: "[").location != NSNotFound else { return (markdown, selections) }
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
        let literalIndex = MarkdownRangeOverlapIndex(structuralRanges + literalRanges)
        let references = document.blocks.filter { $0.kind == .referenceDefinition }
        let excluded = MarkdownRangeOverlapIndex(structuralRanges + literalRanges
            + commentRanges(in: source, markdown: markdown, parser: parser, excluded: literalIndex)
            + references.map(\.sourceRange))

        // The parser discards contained spans during styling. Recover the
        // candidates but accept them in source order so a recognized title or
        // destination cannot be interpreted as another Markdown element.
        let inline = document.spans + parser.parseLinks(markdown) + parser.parseImages(markdown)
        let candidates = inline.filter { $0.linkDestinationRange != nil }.sorted {
            if $0.sourceRange.location == $1.sourceRange.location {
                return $0.sourceRange.length > $1.sourceRange.length
            }
            return $0.sourceRange.location < $1.sourceRange.location
        }
        var enclosing: [MarkdownSpan] = []
        var tokens: [NSRange: String] = [:]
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
        for block in references {
            let line = source.substring(with: block.sourceRange)
            guard let reference = parser.referenceDefinition(from: line),
                  let path = relativePath(reference.destination) else { continue }
            let range = NSRange(location: block.sourceRange.location + reference.destinationRange.location,
                                length: reference.destinationRange.length)
            guard !literalIndex.intersects(NSRange(location: block.sourceRange.location, length: 1)) else { continue }
            tokens[range] = replacement(for: source.substring(with: range), path: path, isImage: false)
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

    private static func mapOffset(_ offset: Int, through range: NSRange, from previous: String, to replacement: String) -> Int {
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
        _ token: String, path: String, prefix: [String], isImage: Bool, replacementPath: String? = nil
    ) -> String? {
        // A destination spanning a quote's soft break includes the next
        // line's quote prefix in source. Keep that unusual token intact.
        guard !token.contains(where: \.isNewline) else { return nil }
        let angled = token.hasPrefix("<") && token.hasSuffix(">")
        let authored = angled ? token.dropFirst().dropLast() : token[...]
        var pathToken = isImage ? authored : authored.prefix { $0 != "#" }
        let suffix = authored.dropFirst(pathToken.count)
        if let replacementPath {
            let destination = replacementPath + suffix
            return angled ? "<" + destination + ">" : destination
        }
        if path.removingPercentEncoding == nil {
            // The resolver treats the entire path literally if any percent
            // escape is invalid. Encode its literal % before prepending a
            // directory whose own generated percent escapes must decode.
            pathToken = pathToken.replacingOccurrences(of: "%", with: "%25")[...]
        }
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
        let base = directories.isEmpty ? "." : directories.joined(separator: "/")
        let destination = base + "/" + pathToken + suffix
        return angled ? "<" + destination + ">" : destination
    }

    private static func quotedFenceRanges(in blocks: [MarkdownBlock], source: NSString, parser: MarkdownParser) -> [NSRange] {
        var result: [NSRange] = []
        var fence: (marker: Character, count: Int)?
        var depth = 0
        var previousEnd = 0
        for block in blocks.filter({ $0.kind == .quote }).sorted(by: { $0.sourceRange.location < $1.sourceRange.location }) {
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
            guard !excluded.intersects(opener), !parser.isEscaped(location: opener.location, in: markdown) else { continue }
            let closer = source.range(of: "-->", range: NSRange(location: cursor, length: source.length - cursor))
            guard closer.location != NSNotFound else { break }
            cursor = NSMaxRange(closer)
            result.append(NSRange(location: opener.location, length: cursor - opener.location))
        }
        return result
    }

    private static func relativeComponents(from target: URL, to base: URL) -> [String] {
        let destination = target.pathComponents
        let directory = base.pathComponents
        let common = zip(destination, directory).prefix { $0.utf8.elementsEqual($1.utf8) }.count
        return Array(repeating: "..", count: directory.count - common)
            + destination.dropFirst(common).map(percentEncodePathComponent)
    }

    private static func percentEncodePathComponent(_ component: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return component.addingPercentEncoding(withAllowedCharacters: safe) ?? component
    }
}
