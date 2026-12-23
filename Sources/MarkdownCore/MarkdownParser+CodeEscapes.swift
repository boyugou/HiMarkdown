import Foundation

extension MarkdownParser {
    /// The block regions whose backticks are structural for inline pairing.
    static func structuralCodeExclusions(in blocks: [MarkdownBlock]) -> [NSRange] {
        blocks.flatMap(\.literalRanges)
    }

    /// `structuralExclusions`: regions whose backtick runs are STRUCTURAL
    /// (fence/math delimiters and their block content, front matter, html
    /// comments) and therefore invisible to inline pairing — per CommonMark,
    /// leaf-block parsing consumes those characters before inline parsing
    /// ever sees them. Without this, a stray inline run paired INTO a fence
    /// delimiter line, forming spans that cross structural boundaries.
    func parseCodeSpans(
        _ source: String,
        structuralExclusions: [NSRange]? = nil,
        blockBoundaries: [NSRange]? = nil
    ) -> [MarkdownSpan] {
        guard source.utf8.contains(UInt8(ascii: "`")) else { return [] }
        // The parser's positions are UTF-16. Index a contiguous buffer while
        // pairing runs so mixed-script text is decoded only once per scan.
        let units = Array(source.utf16)
        let nsSource = source as NSString
        let exclusionIndex = structuralExclusions.map { MarkdownRangeOverlapIndex($0) }
        func isStructural(_ location: Int) -> Bool {
            exclusionIndex?.intersects(NSRange(location: location, length: 1)) ?? false
        }
        // CommonMark runs inline parsing per leaf block, so a code span can
        // cross soft-wrapped lines WITHIN a paragraph but never a block
        // boundary. When boundaries are provided, a closer search stops at
        // the opener's block end — a backtick in one paragraph cannot pair
        // five blocks later and silence everything between.
        let sortedBoundaries = blockBoundaries?
            .filter { $0.length > 0 }
            .sorted { $0.location < $1.location }
        func blockEnd(containing location: Int) -> Int? {
            guard let sortedBoundaries, !sortedBoundaries.isEmpty else { return nil }
            var lo = 0, hi = sortedBoundaries.count - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let r = sortedBoundaries[mid]
                if location < r.location {
                    hi = mid - 1
                } else if location >= NSMaxRange(r) {
                    lo = mid + 1
                } else {
                    return NSMaxRange(r)
                }
            }
            return nil
        }
        var spans: [MarkdownSpan] = []
        var location = 0

        while location < units.count {
            guard units[location] == 0x60,
                  !isEscaped(location: location, in: source),
                  !isStructural(location) else {
                location += 1
                continue
            }

            let delimiterLength = backtickRunLength(at: location, in: units)
            var closingLocation = location + delimiterLength
            let pairingLimit = blockEnd(containing: location) ?? units.count

            while closingLocation < pairingLimit {
                guard units[closingLocation] == 0x60,
                      !isStructural(closingLocation) else {
                    closingLocation += 1
                    continue
                }

                let closingLength = backtickRunLength(at: closingLocation, in: units)
                if closingLength == delimiterLength {
                    let rawContentRange = NSRange(
                        location: location + delimiterLength,
                        length: closingLocation - location - delimiterLength
                    )
                    let normalizedContentRange = normalizedCodeSpanContentRange(rawContentRange, in: nsSource)
                    spans.append(
                        MarkdownSpan(
                            kind: .code,
                            sourceRange: NSRange(
                                location: location,
                                length: closingLocation + closingLength - location
                            ),
                            openingMarkupRange: NSRange(
                                location: location,
                                length: normalizedContentRange.location - location
                            ),
                            contentRange: normalizedContentRange,
                            closingMarkupRange: NSRange(
                                location: normalizedContentRange.location + normalizedContentRange.length,
                                length: closingLocation + closingLength - normalizedContentRange
                                    .location - normalizedContentRange.length
                            )
                        )
                    )
                    location = closingLocation + closingLength
                    break
                }

                closingLocation += closingLength
            }

            if closingLocation >= pairingLimit {
                location += delimiterLength
            }
        }

        return spans
    }

    func normalizedCodeSpanContentRange(_ rawRange: NSRange, in source: NSString) -> NSRange {
        guard rawRange.length >= 2 else { return rawRange }
        let firstCharacter = source.substring(with: NSRange(location: rawRange.location, length: 1))
        let lastCharacter = source.substring(with: NSRange(
            location: rawRange.location + rawRange.length - 1,
            length: 1
        ))
        guard firstCharacter == " ", lastCharacter == " " else { return rawRange }
        let rawContent = source.substring(with: rawRange)
        guard rawContent.contains(where: { $0 != " " }) else { return rawRange }
        return NSRange(location: rawRange.location + 1, length: rawRange.length - 2)
    }

    private func backtickRunLength(at location: Int, in units: [UInt16]) -> Int {
        var length = 0
        while location + length < units.count, units[location + length] == 0x60 {
            length += 1
        }
        return length
    }

    /// Two spaces or a backslash at the end of a line. A backslash breaks the line only where the
    /// text goes on below, and is a character like any other in `C:\Users\` at the end of a text.
    func parseHardLineBreaks(_ source: String, blocks: [MarkdownBlock]) -> [MarkdownSpan] {
        let nsSource = source as NSString
        let lines = SourceLineIndex(source).lines
        // Few documents need this.
        lazy var blockByStart = Dictionary(
            blocks.map { ($0.sourceRange.location, $0) }, uniquingKeysWith: { first, _ in first }
        )
        func textGoesOn(below index: Int) -> Bool {
            guard index + 1 < lines.count,
                  Self.trimmingBlanks(lines[index + 1].contentRange, in: nsSource).length > 0 else { return false }
            let below = lines[index + 1].fullRange.location
            guard let block = blockByStart[lines[index].fullRange.location] else { return true }
            guard let next = blockByStart[below] else { return NSMaxRange(block.contentRange) > below }
            return next.continuesText(of: block, in: nsSource)
        }

        return lines.indices.compactMap { index in
            let line = lines[index]
            guard line.fullRange.length > line.contentRange.length,
                  line.contentRange.length > 0 else { return nil }

            let contentEnd = line.contentRange.location + line.contentRange.length
            let lastCharacterLocation = contentEnd - 1
            let lastCharacter = nsSource.character(at: lastCharacterLocation)
            if lastCharacter == 0x5C {
                guard !isEscaped(location: lastCharacterLocation, in: source), textGoesOn(below: index)
                else { return nil }
                return hardLineBreakSpan(markerRange: NSRange(location: lastCharacterLocation, length: 1))
            }

            var trailingSpaceStart = contentEnd
            while trailingSpaceStart > line.contentRange.location,
                  nsSource.character(at: trailingSpaceStart - 1) == 0x20 {
                trailingSpaceStart -= 1
            }

            let trailingSpaceLength = contentEnd - trailingSpaceStart
            guard trailingSpaceLength >= 2 else { return nil }
            return hardLineBreakSpan(markerRange: NSRange(location: trailingSpaceStart, length: trailingSpaceLength))
        }
    }

    /// Recognizes `<br>`, `<br/>`, and `<br />` (case-insensitive) as hard line
    /// breaks, so a raw `<br>` in prose exports as `<br>` rather than escaped
    /// `&lt;br&gt;`. Treated as a hard line break for parity with the existing
    /// trailing-spaces / trailing-backslash mechanisms.
    func parseInlineHTMLBreaks(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(#"<br\s*/?>"#, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(location: 0, length: (source as NSString).length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isEscaped(location: match.range.location, in: source) else { return nil }
            return hardLineBreakSpan(markerRange: match.range)
        }
    }

    /// Expands only parsed HTML hard breaks for presentation in a cell field
    /// or its accessible reading. Verbatim code and escaped tags stay literal.
    public func textWithInlineHTMLBreaks(_ text: String) -> String {
        let replacements = inlineHTMLBreakReplacements(in: text)
        guard !replacements.isEmpty else { return text }
        let result = NSMutableString(string: text)
        for (range, replacement) in replacements.reversed() {
            result.replaceCharacters(in: range, with: replacement)
        }
        return result as String
    }

    /// Source ranges of the visual break tokens, including any backslashes
    /// decoded with them. Table editing uses these ranges to retain tag spelling.
    package func inlineHTMLBreakReplacements(in text: String, spans: [MarkdownSpan]? = nil) -> [(
        range: NSRange,
        replacement: String
    )] {
        guard text.utf8.contains(0x3C) else { return [] }
        let source = text as NSString
        return (spans ?? parseInlineSpans(text)).compactMap { span in
            let marker = span.sourceRange
            guard span.kind == .hardLineBreak, source.character(at: marker.location) == 0x3C else { return nil }
            var start = marker.location
            while start > 0, source.character(at: start - 1) == 0x5C { start -= 1 }
            // A recognized tag follows an even run of slash escapes. Show
            // each pair as the literal backslash that precedes the line break.
            let slashes = String(repeating: "\\", count: (marker.location - start) / 2)
            return (NSRange(location: start, length: NSMaxRange(marker) - start), slashes + "\n")
        }
    }

    func hardLineBreakSpan(markerRange: NSRange) -> MarkdownSpan {
        MarkdownSpan(
            kind: .hardLineBreak,
            sourceRange: markerRange,
            openingMarkupRange: markerRange,
            contentRange: NSRange(location: markerRange.location + markerRange.length, length: 0),
            closingMarkupRange: NSRange(location: markerRange.location + markerRange.length, length: 0)
        )
    }

    func parseEscapes(_ source: String) -> [MarkdownSpan] {
        let nsSource = source as NSString
        var spans: [MarkdownSpan] = []
        var location = 0

        // Jump to each backslash run, then classify alternating slashes inside
        // that run. This keeps dense backslash input linear; asking `isEscaped`
        // for each slash would repeatedly rescan the same prefix.
        while location + 1 < nsSource.length {
            let next = nsSource.rangeOfCharacter(
                from: Self.backslashCharacterSet,
                options: [],
                range: NSRange(location: location, length: nsSource.length - location)
            )
            guard next.location != NSNotFound, next.location + 1 < nsSource.length else { break }
            let runStart = next.location
            var runEnd = runStart
            while runEnd < nsSource.length, nsSource.character(at: runEnd) == 0x5C {
                runEnd += 1
            }

            var escapeLocation = runStart
            while escapeLocation + 1 < runEnd {
                let escapedLocation = escapeLocation + 1
                let escapedCharacter = nsSource.substring(with: NSRange(location: escapedLocation, length: 1))
                if isBackslashEscapablePunctuation(escapedCharacter) {
                    spans.append(
                        MarkdownSpan(
                            kind: .escape,
                            sourceRange: NSRange(location: escapeLocation, length: 2),
                            openingMarkupRange: NSRange(location: escapeLocation, length: 1),
                            contentRange: NSRange(location: escapedLocation, length: 1),
                            closingMarkupRange: NSRange(location: escapedLocation + 1, length: 0)
                        )
                    )
                }
                escapeLocation += 2
            }

            if runEnd < nsSource.length {
                let trailingEscapedLocation = runEnd
                let trailingSlashEscapesNextCharacter = (runEnd - runStart) % 2 == 1
                if trailingSlashEscapesNextCharacter {
                    let escapedCharacter = nsSource.substring(with: NSRange(
                        location: trailingEscapedLocation,
                        length: 1
                    ))
                    if isBackslashEscapablePunctuation(escapedCharacter) {
                        spans.append(
                            MarkdownSpan(
                                kind: .escape,
                                sourceRange: NSRange(location: runEnd - 1, length: 2),
                                openingMarkupRange: NSRange(location: runEnd - 1, length: 1),
                                contentRange: NSRange(location: trailingEscapedLocation, length: 1),
                                closingMarkupRange: NSRange(location: trailingEscapedLocation + 1, length: 0)
                            )
                        )
                        location = trailingEscapedLocation + 1
                        continue
                    }
                }
            }

            location = runEnd
        }

        return spans
    }

    func isBackslashEscapablePunctuation(_ character: String) -> Bool {
        guard let scalar = character.unicodeScalars.first,
              character.unicodeScalars.count == 1,
              (33...126).contains(Int(scalar.value)) else {
            return false
        }
        return ##"!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~"##.unicodeScalars.contains(scalar)
    }

    func isEscaped(location: Int, in source: String) -> Bool {
        isEscaped(location: location, in: source as NSString)
    }

    // Takes an already-bridged `NSString` — `filterUnescapedOpeningMarkup`
    // calls this overload directly, once per span, since re-bridging the
    // same source string per span added up over a document with many
    // delimited spans of one kind.
    func isEscaped(location: Int, in source: NSString) -> Bool {
        guard location > 0 else { return false }
        var slashCount = 0
        var index = location - 1
        // character(at:) compares the UTF-16 unit (0x5C = backslash) directly,
        // avoiding a per-character String allocation.
        while index >= 0, source.character(at: index) == 0x5C {
            slashCount += 1
            index -= 1
        }
        return slashCount % 2 == 1
    }
}

public extension MarkdownSpan {
    /// Whether this is a line break with no text of `range` behind it, so that there is nothing to break.
    func isBreakBehindLastText(of range: NSRange, in source: NSString) -> Bool {
        guard kind == .hardLineBreak else { return false }
        let rest = NSRange(
            location: NSMaxRange(sourceRange), length: max(0, NSMaxRange(range) - NSMaxRange(sourceRange))
        )
        return source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: rest)
            .location == NSNotFound
    }
}
