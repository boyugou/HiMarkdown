import Foundation

extension MarkdownDOCXExporter {
    private static let stylesDeclaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"

    /// Paragraph and character styles the document body references by `w:styleId`:
    /// `Normal`, `Heading1`…`Heading6`, `CodeBlock`, `Quote`, `Caption` (used for
    /// degraded math/diagram placeholders), and a `Hyperlink` character style.
    static var stylesXML: String {
        var headings = ""
        let headingSizes = [32, 28, 24, 21, 19, 17] // half-points (16pt … 8.5pt)
        for level in 1...6 {
            let size = headingSizes[level - 1]
            headings += """
            <w:style w:type="paragraph" w:styleId="Heading\(level)">\
            <w:name w:val="heading \(level)"/><w:basedOn w:val="Normal"/>\
            <w:pPr><w:keepNext/><w:spacing w:before="320" w:after="120"/><w:outlineLvl w:val="\(level - 1)"/></w:pPr>\
            <w:rPr><w:b/><w:bCs/><w:sz w:val="\(size)"/><w:szCs w:val="\(size)"/></w:rPr>\
            </w:style>
            """
        }
        return stylesDeclaration + """
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">\
        <w:docDefaults><w:rPrDefault><w:rPr>\
        <w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:rPrDefault>\
        <w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault>\
        </w:docDefaults>\
        <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>\
        \(headings)\
        <w:style w:type="paragraph" w:styleId="CodeBlock"><w:name w:val="Code Block"/><w:basedOn w:val="Normal"/>\
        <w:pPr><w:shd w:val="clear" w:color="auto" w:fill="F2F2F2"/><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>\
        <w:rPr><w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Consolas"/><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/>\
        <w:pPr><w:ind w:left="480"/><w:pBdr><w:left w:val="single" w:sz="18" w:space="8" w:color="CCCCCC"/></w:pBdr></w:pPr>\
        <w:rPr><w:i/><w:iCs/><w:color w:val="555555"/></w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Caption"><w:name w:val="Caption"/><w:basedOn w:val="Normal"/>\
        <w:rPr><w:i/><w:iCs/><w:color w:val="666666"/><w:sz w:val="18"/><w:szCs w:val="18"/></w:rPr></w:style>\
        <w:style w:type="character" w:styleId="Hyperlink"><w:name w:val="Hyperlink"/>\
        <w:rPr><w:color w:val="0563C1"/><w:u w:val="single"/></w:rPr></w:style>\
        </w:styles>
        """
    }

    /// Two abstract numbering definitions — one bulleted, one decimal — each
    /// with nine indent levels, plus the `w:num` instances the body references
    /// by `w:numId`: `1` for bullets/tasks, and one instance per ordered-list
    /// run (`2 + i`, with a `startOverride` carrying the run's literal
    /// start number) so separate lists restart instead of continuing one
    /// document-global counter. Nesting is expressed per item via `w:ilvl`.
    static func numberingXML(orderedListInstances: [OrderedListInstance] = []) -> String {
        func levels(format: String, bulletText: String?, delimiter: String = ".") -> String {
            var output = ""
            for level in 0..<9 {
                let indent = 720 + level * 360
                let text = bulletText ?? "%\(level + 1)\(delimiter)"
                let symbolFont = bulletText != nil
                    ? "<w:rFonts w:ascii=\"Symbol\" w:hAnsi=\"Symbol\" w:hint=\"default\"/>"
                    : ""
                output += """
                <w:lvl w:ilvl="\(level)"><w:start w:val="1"/><w:numFmt w:val="\(format)"/>\
                <w:lvlText w:val="\(docxEscapeAttribute(text))"/><w:lvlJc w:val="left"/>\
                <w:pPr><w:ind w:left="\(indent)" w:hanging="360"/></w:pPr>\
                <w:rPr>\(symbolFont)</w:rPr></w:lvl>
                """
            }
            return output
        }
        return stylesDeclaration + """
        <w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">\
        <w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="hybridMultilevel"/>\
        \(levels(format: "bullet", bulletText: "\u{F0B7}"))</w:abstractNum>\
        <w:abstractNum w:abstractNumId="1"><w:multiLevelType w:val="hybridMultilevel"/>\
        \(levels(format: "decimal", bulletText: nil))</w:abstractNum>\
        <w:abstractNum w:abstractNumId="2"><w:multiLevelType w:val="hybridMultilevel"/>\
        \(levels(format: "decimal", bulletText: nil, delimiter: ")"))</w:abstractNum>\
        <w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>\
        \(orderedNumInstances(orderedListInstances))\
        </w:numbering>
        """
    }

    private static func orderedNumInstances(_ instances: [OrderedListInstance]) -> String {
        // With no ordered lists, keep a plain numId 2 instance so any
        // hand-rolled body referencing it still resolves.
        guard !instances.isEmpty else {
            return "<w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>"
        }
        return instances.enumerated().map { index, instance in
            let override = instance.start == 1
                ? ""
                : "<w:lvlOverride w:ilvl=\"\(instance.level)\"><w:startOverride w:val=\"\(instance.start)\"/></w:lvlOverride>"
            let abstractID = instance.delimiter == 0x29 ? 2 : 1
            return "<w:num w:numId=\"\(index + 2)\"><w:abstractNumId w:val=\"\(abstractID)\"/>\(override)</w:num>"
        }.joined()
    }
}
