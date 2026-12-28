import Foundation

extension MarkdownParser {
    package func parseReferenceDefinitions(_ source: String, blocks: [MarkdownBlock]) -> ReferenceDefinitions {
        let nsSource = source as NSString
        // The block parser already classifies reference-definition lines as
        // `.referenceDefinition`, so only those blocks can contribute a
        // definition. Iterating just them avoids allocating a substring for
        // every block in the document (a major cost on long files).
        let codeRanges = blocks.compactMap { block -> NSRange? in
            isCodeBlock(block) ? block.sourceRange : nil
        }
        let codeIndex = MarkdownRangeOverlapIndex(codeRanges)
        var definitions = ReferenceDefinitions()
        // The first definition of a label wins, and `blocks` need not be in source order.
        let definitionBlocks = blocks.filter { $0.kind == .referenceDefinition }
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        for block in definitionBlocks {
            // A `[label]: url` line inside a fenced/indented code block still
            // parses as a reference-definition line block; skip those.
            guard !codeIndex.intersects(block.sourceRange) else { continue }
            let line = nsSource.substring(with: block.sourceRange)
            guard let definition = referenceDefinition(from: line) else { continue }
            if definitions.destinationsByLabel[definition.label] == nil {
                definitions.destinationsByLabel[definition.label] = definition.destination
                if let title = definition.title {
                    definitions.titlesByLabel[definition.label] = title
                }
            }
            definitions.sourceRanges.append(block.sourceRange)
        }
        return definitions
    }

    /// Reads `[label]: address "title"`. The address and the title can also be on lines of their
    /// own. Any other text behind the address makes the whole line ordinary text.
    func referenceDefinition(from text: String)
        -> (label: String, destination: String, title: String?, destinationRange: NSRange)? {
        guard let (label, payloadStart) = referenceLabel(in: text) else { return nil }
        var payload = (text as NSString).substring(from: payloadStart)
        if payload.utf16.contains(where: { $0 == 0x0A || $0 == 0x0D }) {
            payload = String(String.UnicodeScalarView(payload.unicodeScalars.map {
                $0 == "\n" || $0 == "\r" ? " " : $0
            }))
        }
        let (destination, title, token) = linkPayload(from: payload)
        guard !destination.isEmpty else { return nil }
        if title == nil {
            let rest = NSRange(location: NSMaxRange(token), length: payload.utf16.count - NSMaxRange(token))
            guard Self.trimmingBlanks(rest, in: payload as NSString).length == 0 else { return nil }
        }
        return (label, destination, title, NSRange(location: payloadStart + token.location, length: token.length))
    }

    /// The label of a definition and where the text behind its colon starts.
    func referenceLabel(in line: String) -> (label: String, end: Int)? {
        let nsLine = line as NSString
        let indentationLength = leadingMarkdownIndentLength(in: line)
        guard indentationLength <= 3,
              indentationLength < nsLine.length,
              nsLine.character(at: indentationLength) == 0x5B,
              let labelEnd = closingBracketLocation(from: indentationLength + 1, in: nsLine, source: line),
              labelEnd + 1 < nsLine.length,
              nsLine.character(at: labelEnd + 1) == 0x3A else {
            return nil
        }
        let labelRange = NSRange(location: indentationLength + 1, length: labelEnd - indentationLength - 1)
        let rawLabel = nsLine.substring(with: labelRange)
        // A `[^…]` label is reserved for footnote definitions; never claim it
        // as a reference-link definition (even when footnotes are disabled),
        // so prose like `[^1]: note` does not generate a stray reference link.
        guard !rawLabel.hasPrefix("^"), let label = normalizedReferenceLabel(rawLabel) else { return nil }
        return (label, labelEnd + 2)
    }

    func parseImages(_ source: String) -> [MarkdownSpan] {
        scanLinkOpeners(source, isImage: true) { location in
            parseInlineLinkOrImage(source: source, openingLocation: location, isImage: true)
        }
    }

    func parseReferenceImages(
        _ source: String,
        definitions: [String: String],
        titles: [String: String]
    ) -> [MarkdownSpan] {
        guard !definitions.isEmpty else { return [] }
        return scanLinkOpeners(source, isImage: true) { location in
            parseReferenceLinkOrImage(
                source: source,
                openingLocation: location,
                isImage: true,
                definitions: definitions,
                titles: titles
            )
        }
    }

    func parseLinks(_ source: String) -> [MarkdownSpan] {
        scanLinkOpeners(source, isImage: false) { location in
            parseInlineLinkOrImage(source: source, openingLocation: location, isImage: false)
        }
    }

    func parseReferenceLinks(
        _ source: String,
        definitions: [String: String],
        titles: [String: String]
    ) -> [MarkdownSpan] {
        guard !definitions.isEmpty else { return [] }
        return scanLinkOpeners(source, isImage: false) { location in
            parseReferenceLinkOrImage(
                source: source,
                openingLocation: location,
                isImage: false,
                definitions: definitions,
                titles: titles
            )
        }
    }

    /// Find the ASCII openers in the string's UTF-8 view. Only candidate
    /// positions need a UTF-16 offset for the source model and TextKit.
    private func scanLinkOpeners(_ source: String, isImage: Bool, parse: (Int) -> MarkdownSpan?) -> [MarkdownSpan] {
        let bytes = source.utf8
        let marker = isImage ? UInt8(ascii: "!") : UInt8(ascii: "[")
        var cursor = bytes.startIndex
        var spans: [MarkdownSpan] = []
        while let start = bytes[cursor...].firstIndex(of: marker) {
            cursor = bytes.index(after: start)
            if isImage {
                guard cursor < bytes.endIndex, bytes[cursor] == UInt8(ascii: "[") else { continue }
            }
            let location = start.utf16Offset(in: source)
            if !isImage, start > bytes.startIndex, bytes[bytes.index(before: start)] == UInt8(ascii: "!"),
               !isEscaped(location: location - 1, in: source) { continue }
            guard !isEscaped(location: location, in: source), let span = parse(location) else { continue }
            spans.append(span)
            cursor = String.Index(utf16Offset: NSMaxRange(span.sourceRange), in: source)
        }
        return spans
    }

    private func parseReferenceLinkOrImage(
        source: String,
        openingLocation: Int,
        isImage: Bool,
        definitions: [String: String],
        titles: [String: String]
    ) -> MarkdownSpan? {
        let nsSource = source as NSString
        let openingLength = isImage ? 2 : 1
        let textStart = openingLocation + openingLength
        guard let closingBracket = closingBracketLocation(from: textStart, in: nsSource, source: source)
        else { return nil }
        let contentRange = NSRange(location: textStart, length: closingBracket - textStart)
        guard isImage || contentRange.length > 0 else { return nil }

        if closingBracket + 1 < nsSource.length,
           nsSource.substring(with: NSRange(location: closingBracket + 1, length: 1)) == "[" {
            return parseFullOrCollapsedReferenceLinkOrImage(
                source: source,
                openingLocation: openingLocation,
                isImage: isImage,
                textRange: contentRange,
                closingBracket: closingBracket,
                definitions: definitions,
                titles: titles
            )
        }

        guard closingBracket + 1 >= nsSource.length ||
            nsSource.substring(with: NSRange(location: closingBracket + 1, length: 1)) != "(",
            let label = normalizedReferenceLabel(nsSource.substring(with: contentRange)),
            let destination = definitions[label] else {
            return nil
        }
        let title = titles[label]

        if isImage {
            return MarkdownSpan(
                kind: .image(altText: nsSource.substring(with: contentRange), destination: destination, title: title),
                sourceRange: NSRange(location: openingLocation, length: closingBracket + 1 - openingLocation),
                openingMarkupRange: NSRange(location: openingLocation, length: openingLength),
                contentRange: contentRange,
                closingMarkupRange: NSRange(location: closingBracket, length: 1)
            )
        }
        return MarkdownSpan(
            kind: .link(destination: destination, title: title),
            sourceRange: NSRange(location: openingLocation, length: closingBracket + 1 - openingLocation),
            openingMarkupRange: NSRange(location: openingLocation, length: openingLength),
            contentRange: contentRange,
            closingMarkupRange: NSRange(location: closingBracket, length: 1)
        )
    }

    private func parseFullOrCollapsedReferenceLinkOrImage(
        source: String,
        openingLocation: Int,
        isImage: Bool,
        textRange: NSRange,
        closingBracket: Int,
        definitions: [String: String],
        titles: [String: String]
    ) -> MarkdownSpan? {
        let nsSource = source as NSString
        let labelStart = closingBracket + 2
        guard let labelEnd = closingBracketLocation(from: labelStart, in: nsSource, source: source) else { return nil }
        let explicitLabelRange = NSRange(location: labelStart, length: labelEnd - labelStart)
        let explicitLabel = nsSource.substring(with: explicitLabelRange)
        let fallbackLabel = nsSource.substring(with: textRange)
        guard let label = normalizedReferenceLabel(explicitLabel.isEmpty ? fallbackLabel : explicitLabel),
              let destination = definitions[label] else { return nil }
        let title = titles[label]

        if isImage {
            return MarkdownSpan(
                kind: .image(altText: nsSource.substring(with: textRange), destination: destination, title: title),
                sourceRange: NSRange(location: openingLocation, length: labelEnd + 1 - openingLocation),
                openingMarkupRange: NSRange(location: openingLocation, length: 2),
                contentRange: textRange,
                closingMarkupRange: NSRange(location: closingBracket, length: labelEnd + 1 - closingBracket)
            )
        }
        return MarkdownSpan(
            kind: .link(destination: destination, title: title),
            sourceRange: NSRange(location: openingLocation, length: labelEnd + 1 - openingLocation),
            openingMarkupRange: NSRange(location: openingLocation, length: 1),
            contentRange: textRange,
            closingMarkupRange: NSRange(location: closingBracket, length: labelEnd + 1 - closingBracket)
        )
    }

    private func parseInlineLinkOrImage(source: String, openingLocation: Int, isImage: Bool) -> MarkdownSpan? {
        let nsSource = source as NSString
        let openingLength = isImage ? 2 : 1
        let textStart = openingLocation + openingLength
        guard let closingBracket = closingBracketLocation(from: textStart, in: nsSource, source: source),
              closingBracket + 1 < nsSource.length,
              nsSource.substring(with: NSRange(location: closingBracket + 1, length: 1)) == "(",
              let closingParen = closingParenthesisLocation(from: closingBracket + 2, in: nsSource, source: source)
        else { return nil }

        let contentRange = NSRange(location: textStart, length: closingBracket - textStart)
        guard isImage || contentRange.length > 0 else { return nil }

        let destinationPayloadRange = NSRange(location: closingBracket + 2, length: closingParen - closingBracket - 2)
        let (destination, title, token) = linkPayload(from: nsSource.substring(with: destinationPayloadRange))
        let sourceRange = NSRange(location: openingLocation, length: closingParen + 1 - openingLocation)
        let closingMarkupRange = NSRange(location: closingBracket, length: closingParen + 1 - closingBracket)
        let tokenRange = NSRange(location: destinationPayloadRange.location + token.location, length: token.length)

        if isImage {
            return MarkdownSpan(
                kind: .image(altText: nsSource.substring(with: contentRange), destination: destination, title: title),
                sourceRange: sourceRange,
                openingMarkupRange: NSRange(location: openingLocation, length: openingLength),
                contentRange: contentRange,
                closingMarkupRange: closingMarkupRange,
                linkDestinationRange: tokenRange
            )
        }
        return MarkdownSpan(
            kind: .link(destination: destination, title: title),
            sourceRange: sourceRange,
            openingMarkupRange: NSRange(location: openingLocation, length: openingLength),
            contentRange: contentRange,
            closingMarkupRange: closingMarkupRange,
            linkDestinationRange: tokenRange
        )
    }

    private func isCodeBlock(_ block: MarkdownBlock) -> Bool {
        if case .fencedCodeBlock = block.kind { return true }
        return block.kind == .indentedCodeBlock
    }
}
