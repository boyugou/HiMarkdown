import Foundation

extension MarkdownParser {
    /// Max characters scanned for a link/image text's closing `]`. Bounds the
    /// otherwise O(n²) cost of a long line full of unmatched `[` (each `[` would
    /// rescan to end). Matches cmark's reference-label limit; link text longer
    /// than this is treated as a literal `[`. Destinations (the `(…)` scan) are
    /// NOT capped this tightly because a base64 data URL is legitimately huge.
    private static let maxLinkTextLookahead = 1000
    private static let maxDestinationLookahead = 1 << 20 // 1 MB — fits big data URLs, still bounded

    func closingBracketLocation(from location: Int, in nsSource: NSString, source: String) -> Int? {
        matchingCloseLocation(
            open: "[",
            close: "]",
            from: location,
            in: nsSource,
            source: source,
            maxLookahead: Self.maxLinkTextLookahead
        )
    }

    func closingParenthesisLocation(from location: Int, in nsSource: NSString, source: String) -> Int? {
        // A pointy-bracket destination (`<...>`) ends at its `>`; any `(`/`)`
        // inside it is literal URL text, not nesting. Skip past the `>` before
        // balancing parens, or an unbalanced `(` in the URL (e.g. `<.../a(b>`)
        // would swallow the `)` that ends the link and the whole construct would
        // fail to parse. `linkDestinationAndTitle` already reads the pointy form
        // the same way (first `>`); keep the two stages in agreement.
        let scanStart = parenScanStartSkippingPointyDestination(from: location, in: nsSource)
        return matchingCloseLocation(
            open: "(",
            close: ")",
            from: scanStart,
            in: nsSource,
            source: source,
            maxLookahead: Self.maxDestinationLookahead
        )
    }

    /// If the link payload begins (after optional leading spaces/tabs) with a
    /// pointy-bracket destination, returns the index just past its closing `>`;
    /// otherwise returns `location` unchanged.
    private func parenScanStartSkippingPointyDestination(from location: Int, in nsSource: NSString) -> Int {
        let limit = min(nsSource.length, location + Self.maxDestinationLookahead)
        var cursor = location
        while cursor < limit {
            let unit = nsSource.character(at: cursor)
            if unit == 0x20 || unit == 0x09 { cursor += 1; continue } // space / tab
            guard unit == 0x3C else { return location } // not '<' → no pointy destination
            var inner = cursor + 1
            while inner < limit {
                let innerUnit = nsSource.character(at: inner)
                if innerUnit == 0x0A || innerUnit == 0x0D { return location } // unclosed on this line
                if innerUnit == 0x3E { return inner + 1 } // '>'
                inner += 1
            }
            return location
        }
        return location
    }

    /// Scans forward for the unescaped `close` delimiter that balances any
    /// nested `open`/`close` pairs, stopping at a line break or after
    /// `maxLookahead` characters. Reads one UTF-16 unit per position
    /// (`character(at:)`) rather than allocating a one-char `String` per
    /// position — the scan crosses a link/image destination that can be a 200 KB
    /// inline base64 data URL.
    private func matchingCloseLocation(
        open: Unicode.Scalar, close: Unicode.Scalar,
        from location: Int, in nsSource: NSString, source: String, maxLookahead: Int
    ) -> Int? {
        let openUnit = UInt16(open.value)
        let closeUnit = UInt16(close.value)
        var depth = 0
        var cursor = location
        let limit = min(nsSource.length, location + maxLookahead)
        while cursor < limit {
            let unit = nsSource.character(at: cursor)
            if unit == 0x0A || unit == 0x0D { return nil } // \n or \r
            if unit == openUnit, !isEscaped(location: cursor, in: source) {
                depth += 1
            } else if unit == closeUnit, !isEscaped(location: cursor, in: source) {
                if depth == 0 { return cursor }
                depth -= 1
            }
            cursor += 1
        }
        return nil
    }

    /// Split a link/image `(...)` payload into a destination and an optional
    /// CommonMark title.
    ///
    /// The title is the segment after the destination, separated by
    /// whitespace and wrapped in matching `"..."`, `'...'`, or `(...)` quote
    /// runs that close before the end of the payload. A malformed title (an
    /// unclosed quote, or junk between the closing quote and the payload end)
    /// yields a `nil` title while leaving the destination intact.
    func linkDestinationAndTitle(from payload: String) -> (destination: String, title: String?) {
        let parts = linkPayload(from: payload)
        return (parts.destination, parts.title)
    }

    func linkPayload(from payload: String) -> (destination: String, title: String?, token: NSRange) {
        let trimmed = payload.trimmingCharacters(in: .whitespaces)
        let token = Self.linkDestinationToken(in: trimmed)
        let destination = token.hasPrefix("<") && token.hasSuffix(">") ? token.dropFirst().dropLast() : token
        let leading = trimmed.isEmpty || payload == trimmed
            ? 0
            : (payload as NSString).rangeOfCharacter(from: CharacterSet.whitespaces.inverted).location
        return (
            Self.unescapeBackslashEscapes(destination),
            title(from: trimmed[token.endIndex...]),
            NSRange(location: leading, length: token.utf16.count)
        )
    }

    private static func linkDestinationToken(in payload: String) -> Substring {
        if payload.hasPrefix("<"), let closingAngle = payload.firstIndex(of: ">") {
            return payload[...closingAngle]
        }
        return payload.prefix { $0 != " " && $0 != "\t" }
    }

    /// Extract a CommonMark title from the post-destination remainder, or
    /// `nil` when the remainder is empty or not a well-formed quoted title.
    func title(from remainder: Substring) -> String? {
        let candidate = remainder.drop(while: { $0 == " " || $0 == "\t" })
        guard let opener = candidate.first else { return nil }
        let closer: Character
        switch opener {
        case "\"": closer = "\""
        case "'": closer = "'"
        case "(": closer = ")"
        default: return nil
        }
        let body = candidate.dropFirst()
        // Find the closing delimiter while honoring CommonMark backslash escapes:
        // a `\"` inside a `"…"` title is literal content, not the close. A plain
        // `firstIndex(of:)` would stop at the first escaped delimiter and then
        // reject the title as malformed, silently dropping the user's content.
        var closingIndex: Substring.Index?
        var escaped = false
        var cursor = body.startIndex
        while cursor < body.endIndex {
            let character = body[cursor]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == closer {
                closingIndex = cursor
                break
            }
            cursor = body.index(after: cursor)
        }
        guard let closingIndex else { return nil }
        // Anything other than trailing whitespace after the closing quote run
        // means the title is malformed; reject it rather than truncating.
        let afterClose = body[body.index(after: closingIndex)...]
        guard afterClose.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
        return Self.unescapeBackslashEscapes(body[..<closingIndex])
    }

    /// Resolves CommonMark backslash escapes in a link destination or title: a
    /// backslash before any ASCII punctuation character is dropped and the
    /// punctuation kept literally (`\"` → `"`, `\_` → `_`), while a backslash
    /// before any other character (or a trailing lone backslash) stays literal.
    /// The returned string is the semantic value: a path a link click can resolve,
    /// an HTML `title=` attribute, or a hover tooltip.
    private static func unescapeBackslashEscapes(_ raw: Substring) -> String {
        guard raw.contains("\\") else { return String(raw) }
        var result = ""
        result.reserveCapacity(raw.count)
        var escaped = false
        for character in raw {
            if escaped {
                if !asciiPunctuation.contains(character) {
                    result.append("\\")
                }
                result.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        if escaped {
            result.append("\\")
        }
        return result
    }

    private static let asciiPunctuation: Set<Character> = Set(##"!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~"##)

    package func normalizedReferenceLabel(_ label: String) -> String? {
        let words = label
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
            .map { $0.lowercased() }
        guard !words.isEmpty else { return nil }
        return words.joined(separator: " ")
    }
}
