import Foundation

extension MarkdownDOCXExporter.DocumentBuilder {
    /// Walks the document's blocks into the inner XML of `<w:body>`: one paragraph
    /// (`w:p`) or table (`w:tbl`) per logical construct. List runs, tables, and
    /// footnote definitions consume multiple parser blocks at once. Footnote
    /// definitions are gathered and appended as an endnote-style section at the
    /// end so references and definitions read together.
    func buildDocumentXML() -> String {
        // Per-line blocks inside a fenced code body are skipped; the
        // `.fencedCodeBlock` renders the body once.
        let fencedRanges = blocks.compactMap { block -> NSRange? in
            if case .fencedCodeBlock = block.kind { return block.sourceRange }
            return nil
        }
        func insideFence(_ block: MarkdownBlock) -> Bool {
            if case .fencedCodeBlock = block.kind { return false }
            return fencedRanges.contains { NSIntersectionRange($0, block.sourceRange).length > 0 }
        }

        var output = ""
        var footnoteSection = ""
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            if insideFence(block) { index += 1; continue }
            switch block.kind {
            case .blank, .htmlComment, .referenceDefinition,
                 .fencedCodeDelimiter, .mathBlockDelimiter:
                index += 1
            case .frontMatter:
                // The editor shows front matter as a visible metadata card; export
                // must not silently drop it. `contentRange` already excludes the
                // opening/closing `---`/`+++` delimiter lines.
                let content = substring(block.contentRange)
                if !content.isEmpty {
                    output += codeLineParagraphs(content)
                }
                index += 1
            case .heading(let level):
                output += headingParagraph(block, level: level)
                index += 1
            case .paragraph:
                var runEnd = index + 1
                while runEnd < blocks.count, case .paragraph = blocks[runEnd].kind { runEnd += 1 }
                output += paragraphRun(blocks[index..<runEnd])
                index = runEnd
            case .htmlBlock:
                output += plainParagraph(substring(block.sourceRange))
                index += 1
            case .thematicBreak:
                output += thematicBreakParagraph()
                index += 1
            case .quote:
                var runEnd = index + 1
                while runEnd < blocks.count {
                    if blocks[runEnd].kind == .quote { runEnd += 1; continue }
                    if case .paragraph = blocks[runEnd].kind,
                       blocks[runEnd - 1].kind == .quote || blocks[runEnd - 1].kind == .paragraph {
                        runEnd += 1; continue
                    }
                    break
                }
                output += quoteParagraphs(blocks[index..<runEnd])
                index = runEnd
            case .unorderedListItem, .orderedListItem, .taskListItem:
                let (xml, runEnd) = listRun(from: index)
                output += xml
                index = runEnd
            case .fencedCodeBlock(let language):
                output += fencedCodeParagraphs(block, language: language)
                index += 1
            case .indentedCodeBlock:
                output += codeLineParagraphs(substring(block.contentRange))
                index += 1
            case .mathBlock:
                output += mathBlockParagraphs(substring(block.contentRange))
                index += 1
            case .alert(let kind):
                output += alertParagraphs(block, kind: kind)
                index += 1
            case .tableHeaderRow:
                let (xml, consumed) = tableXML(headerIndex: index)
                output += xml
                index += consumed
            case .tableSeparatorRow:
                let (xml, consumed) = headerlessTableXML(separatorIndex: index)
                output += xml
                index += consumed
            case .tableDataRow:
                output += paragraphRun(blocks[index..<(index + 1)])
                index += 1
            case .definitionTerm:
                output += definitionTermParagraph(block)
                index += 1
            case .definitionDescription:
                output += definitionDescriptionParagraph(block)
                index += 1
            case .tableOfContents:
                output += tableOfContentsParagraphs()
                index += 1
            case .footnoteDefinition:
                footnoteSection += footnoteDefinitionParagraphs(block, blocks: blocks, index: &index)
            }
        }

        if !footnoteSection.isEmpty {
            output += thematicBreakParagraph()
            output += footnoteSection
        }
        return output
    }

    // MARK: - Paragraph builders

    private func headingParagraph(_ block: MarkdownBlock, level: Int) -> String {
        let clamped = max(1, min(6, level))
        let runs = renderInlineRuns(in: block.contentRange)
        let content: String
        if let bookmark = headingBookmark(at: block.sourceRange.location) {
            content = "<w:bookmarkStart w:id=\"\(bookmark)\" w:name=\"\(MarkdownDOCXExporter.headingBookmarkName(bookmark))\"/>\(runs)<w:bookmarkEnd w:id=\"\(bookmark)\"/>"
        } else {
            content = runs
        }
        return "<w:p><w:pPr><w:pStyle w:val=\"Heading\(clamped)\"/></w:pPr>\(content)</w:p>"
    }

    private func paragraphRun(_ run: ArraySlice<MarkdownBlock>) -> String {
        var runs = ""
        var first = true
        for block in run {
            if !first { runs += "<w:r><w:br/></w:r>" }
            runs += renderInlineRuns(in: block.contentRange)
            first = false
        }
        return "<w:p>\(runs)</w:p>"
    }

    func plainParagraph(_ text: String) -> String {
        var runs = ""
        var first = true
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if !first { runs += "<w:r><w:br/></w:r>" }
            runs += MarkdownDOCXExporter.run(String(line), style: RunStyle())
            first = false
        }
        return "<w:p>\(runs)</w:p>"
    }

    func thematicBreakParagraph() -> String {
        "<w:p><w:pPr><w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"AAAAAA\"/></w:pBdr></w:pPr></w:p>"
    }
}
