import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func fencedCodeEdit(
        text: String,
        selectedRange: NSRange,
        defaultLanguage: String = CodeFenceLanguageCompletion.defaultLanguage
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        if let unwrappedEdit = editByRemovingFencedCodeBlock(source: source, selectedRange: selectedRange) {
            return unwrappedEdit
        }

        let language = CodeFenceLanguageCompletion.sanitized(defaultLanguage)
        if selectedRange.length == 0 {
            return insertionEdit(in: source, selectedRange: selectedRange) { newline in
                ("```\(language)\(newline)\(newline)```", ("```\(language)" + newline).utf16.count)
            }
        }

        // The line's own ending stays, so the closing fence cannot run into the next line.
        let lines = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedRange = lineContentRange(in: source, lineRange: lines)
        let content = source.substring(with: affectedRange)
        let newline = inferredNewline(in: source, lineRange: lines, insertionLocation: selectedRange.location)
        let fence = fence(around: content)
        let quote = sharedQuote(ofLinesIn: lines, source: source)
        let opening = "\(quote)\(fence)\(language)\(newline)"

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: "\(opening)\(content)\(newline)\(quote)\(fence)",
            selectedRangeAfterEdit: NSRange(
                location: affectedRange.location + opening.utf16.count, length: content.utf16.count
            )
        )
    }

    /// Longer than the backticks at the start of any line of `code`, which would close the block.
    private static func fence(around code: String) -> String {
        let runs = code.components(separatedBy: .newlines).map { line -> Int in
            line.drop { $0 == " " || $0 == "\t" || $0 == ">" }.prefix { $0 == "`" }.count
        }
        return String(repeating: "`", count: max(3, (runs.max() ?? 0) + 1))
    }

    /// The markers in front of every line of `lines`, if all of them are in the same quote. The fences
    /// need them too, or the quote ends at the first one.
    private static func sharedQuote(ofLinesIn lines: NSRange, source: NSString) -> String {
        let first = MarkdownStyledLine(in: source, at: lines.location)
        var line = first
        while first.quoteDepth > 0, let next = line.next(in: source), next.range.location < NSMaxRange(lines) {
            guard next.quoteDepth == first.quoteDepth else { return "" }
            line = next
        }
        return source.substring(with: first.quote)
    }

    /// The code block as a text style. Inside a fenced block it takes the fences
    /// away; elsewhere the caret's line or the selected lines become code. An
    /// empty line starts an empty block.
    static func codeStyleEdit(
        text: String, selectedRange: NSRange, sourceOrderedBlocks blocks: [MarkdownBlock]
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else { return nil }
        if let block = fencedBlock(enclosing: selectedRange, blocks: blocks, in: source) {
            return removingFences(of: block, in: source, selection: selectedRange)
        }
        let line = MarkdownStyledLine(in: source, at: selectedRange.location)
        guard selectedRange.length == 0, !line.isBlank else {
            return fencedCodeEdit(text: text, selectedRange: selectedRange)
        }
        // The line has one type at a time, so its list or heading marker goes.
        let newline = inferredNewline(in: source, lineRange: line.range, insertionLocation: selectedRange.location)
        let quote = source.substring(with: line.quote)
        let start = line.heading.map { NSMaxRange($0.marker) } ?? line.textStart
        let end = line.heading.map { NSMaxRange($0.text) } ?? NSMaxRange(line.content)
        let code = source.substring(with: NSRange(location: start, length: end - start))
        let fence = fence(around: code)
        let opening = "\(fence)\(newline)\(quote)"
        let caret = min(max(selectedRange.location, start), end) - start
        return MarkdownBlockEdit(
            replacementRange: line.content,
            replacementString: "\(opening)\(code)\(newline)\(quote)\(fence)",
            selectedRangeAfterEdit: NSRange(
                location: line.content.location + opening.utf16.count + caret, length: 0
            )
        )
    }

    /// The fenced code block around the whole selection, if the code style can take its fences away.
    static func fencedBlock(
        enclosing selection: NSRange, blocks: [MarkdownBlock], in source: NSString
    ) -> NSRange? {
        guard isValidSelectionRange(selection, in: source) else { return nil }
        let lines = affectedLineRange(in: source, selectedRange: selection)
        func encloses(_ block: NSRange) -> Bool {
            block.location <= lines.location && NSMaxRange(lines) <= NSMaxRange(source.lineRange(for: block))
        }
        let block = blocks.first { block in
            guard case .fencedCodeBlock = block.kind else { return false }
            return encloses(block.sourceRange)
        }
        return block?.sourceRange ?? MarkdownFencedCodePaste.quotedFences(in: blocks, source: source, near: lines)
            .first { encloses($0.range) }?.range
    }

    /// The code becomes text of its own, apart from the paragraphs around the block.
    private static func removingFences(
        of block: NSRange, in source: NSString, selection: NSRange
    ) -> MarkdownBlockEdit? {
        let opening = MarkdownStyledLine(in: source, at: block.location)
        let above = opening.previous(in: source).map { $0.isBlank ? "" : opening.separator(from: $0, in: source) }
        var edits: [MarkdownBlockEdit.SourceReplacement] = [.init(range: opening.range, text: above ?? "")]
        let last = MarkdownStyledLine(in: source, at: NSMaxRange(lineContentRange(
            in: source, lineRange: source.lineRange(for: block)
        )))
        if last.range.location > opening.range.location,
           MarkdownBlockMarkerParser.isFenceLine(source.substring(with: last.content)) {
            let below = last.next(in: source).map { $0.isBlank ? "" : $0.separator(from: last, in: source) }
            edits.append(.init(range: last.range, text: below ?? ""))
        }
        return MarkdownBlockEdit.replacing(edits, in: source, preserving: selection)
    }

    /// Replaces the language token on a fenced-code opening line, preserving
    /// the fence, spacing, and any options. Clearing a language leaves `text`
    /// when options follow, so the first option cannot become the language.
    ///
    /// This is the source-edit core of the rendered-view language picker: a click
    /// on the code block's language label resolves the opening fence line and
    /// calls this; selecting a language applies the returned edit.
    static func setFencedCodeLanguageEdit(
        text: String,
        openingFenceLineLocation: Int,
        language: String
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard let token = CodeFenceLanguageCompletion.languageToken(
            in: source,
            at: openingFenceLineLocation,
            allowingQuote: true
        ) else { return nil }
        let tokenEnd = NSMaxRange(token.range)
        let options = source.substring(with: NSRange(location: tokenEnd, length: NSMaxRange(token.line) - tokenEnd))
        let trimmedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement = trimmedLanguage.isEmpty && options.contains(where: { !$0.isWhitespace })
            ? CodeFenceLanguageCompletion.explicitPlainTextLanguage
            : trimmedLanguage
        guard replacement != source.substring(with: token.range) else { return nil }
        return MarkdownBlockEdit(
            replacementRange: token.range,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: token.range.location + replacement.utf16.count, length: 0)
        )
    }

    private static func editByRemovingFencedCodeBlock(
        source: NSString,
        selectedRange: NSRange
    ) -> MarkdownBlockEdit? {
        guard selectedRange.length > 0 else {
            return nil
        }

        let openingLineRange = source.lineRange(for: NSRange(location: max(0, selectedRange.location - 1), length: 0))
        let openingLine = source.substring(with: lineContentRange(in: source, lineRange: openingLineRange))
        let itemFence = MarkdownCodeFence(startingItemOn: openingLineRange, in: source)
        guard itemFence != nil || MarkdownBlockMarkerParser.isFenceLine(openingLine) else {
            return nil
        }

        let selectedEnd = selectedRange.location + selectedRange.length
        guard let closingLineLocation = lineLocationAfterSelection(in: source, selectedEnd: selectedEnd) else {
            return nil
        }

        let closingLineRange = source.lineRange(for: NSRange(location: closingLineLocation, length: 0))
        let closingLine = source.substring(with: lineContentRange(in: source, lineRange: closingLineRange))
        guard MarkdownBlockMarkerParser.isFenceLine(closingLine) else {
            return nil
        }

        // The code of a list item becomes the text behind its marker.
        let start = itemFence?.location ?? openingLineRange.location
        var kept = selectedRange
        if let itemFence {
            let indentation = MarkdownListMarkerGeometry.leadingLength(
                in: source, line: selectedRange, column: itemFence.itemColumn
            )
            kept = NSRange(location: kept.location + indentation, length: kept.length - indentation)
        }
        // Without its line break in the selection, the code would run into the text below the block.
        let last = source.character(at: selectedEnd - 1)
        let end = last == 0x0A || last == 0x0D
            ? NSMaxRange(closingLineRange)
            : NSMaxRange(lineContentRange(in: source, lineRange: closingLineRange))
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: start, length: end - start),
            replacementString: source.substring(with: kept),
            selectedRangeAfterEdit: NSRange(location: start, length: kept.length)
        )
    }

    private static func lineLocationAfterSelection(in source: NSString, selectedEnd: Int) -> Int? {
        guard selectedEnd < source.length else {
            return nil
        }

        let character = source.substring(with: NSRange(location: selectedEnd, length: 1))
        if character == "\r" {
            let nextLocation = selectedEnd + 1
            if nextLocation < source.length,
               source.substring(with: NSRange(location: nextLocation, length: 1)) == "\n" {
                return nextLocation + 1 < source.length ? nextLocation + 1 : nil
            }
            return nextLocation < source.length ? nextLocation : nil
        }

        if character == "\n" {
            let nextLocation = selectedEnd + 1
            return nextLocation < source.length ? nextLocation : nil
        }

        return selectedEnd
    }
}
