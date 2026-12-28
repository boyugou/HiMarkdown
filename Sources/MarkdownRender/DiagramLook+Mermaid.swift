import Foundation

/// The look in the words of Mermaid's `base` theme, and a short style sheet for what its variables
/// do not reach.
extension DiagramLook {
    static let typeface = """
    -apple-system, BlinkMacSystemFont, "PingFang SC", "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif
    """

    /// Eight hues in an order in which neighbors stay apart for people with a color vision
    /// deficiency too.
    private var hues: [DiagramColor] {
        (isDark
            ? [0x338CED, 0xE76624, 0x00A888, 0xD28E05, 0xE24D8B, 0x0AAC23, 0x9887EF, 0xEB6263]
            : [0x257DE0, 0xF47230, 0x00B894, 0xF2A600, 0xEE7FAC, 0x008A17, 0x6A4CE2, 0xEC4647])
            .map(DiagramColor.init(hex:))
    }

    /// Hues behind text are pale enough for the page's text color.
    private var tints: [DiagramColor] { hues.map { $0.mixed(into: page, isDark ? 0.3 : 0.2) } }
    private var tintBorders: [DiagramColor] { hues.map { $0.mixed(into: page, 0.75) } }
    private var border: DiagramColor { line.mixed(into: page, 0.45) }
    private var faint: DiagramColor { line.mixed(into: page, 0.22) }
    /// The surface behind a group of boxes, between the page and a box.
    private var group: DiagramColor { fill.mixed(into: page, 0.45) }

    /// The argument of `mermaid.initialize`. A diagram that names a theme itself keeps that theme.
    func mermaidOptions(keepsOwnTheme: Bool) -> [String: Any] {
        // 'strict' (Mermaid's default) escapes HTML in labels and removes scripts from links, which
        // matters because exports copy the drawing into their page.
        var options: [String: Any] = [
            "startOnLoad": false, "securityLevel": "strict", "fontFamily": Self.typeface, "fontSize": textSize,
        ]
        let label = ["labelFontSize": textSize - 2, "titleFontSize": textSize - 1]
        let details: [String: [String: Any]] = [
            "sequence": [
                "width": 130, "height": 44,
                "actorFontSize": textSize, "messageFontSize": textSize, "noteFontSize": textSize - 1,
                "actorFontFamily": Self.typeface, "messageFontFamily": Self.typeface, "noteFontFamily": Self.typeface,
            ],
            "gantt": [
                "useWidth": 680, "fontSize": textSize - 2, "sectionFontSize": textSize - 2,
                "barHeight": 24, "barGap": 6, "topPadding": 56, "leftPadding": 100,
            ],
            "journey": [
                "height": 44, "taskFontSize": textSize - 1, "taskFontFamily": Self.typeface,
                "titleFontSize": "\(textSize + 2)px", "titleFontFamily": Self.typeface, "actorColours": hues.map(\.hex),
            ],
            "quadrantChart": [
                "titleFontSize": textSize + 2, "quadrantLabelFontSize": textSize, "pointLabelFontSize": textSize - 2,
                "xAxisLabelFontSize": textSize - 1, "yAxisLabelFontSize": textSize - 1,
            ],
            "xyChart": [
                "width": 640, "height": 400, "titleFontSize": textSize + 2, "legendFontSize": textSize - 1,
                "xAxis": label, "yAxis": label,
            ],
            "radar": ["width": 420, "height": 420],
            "venn": ["width": 560, "height": 340],
            "treemap": ["valueFontSize": textSize - 2, "labelFontSize": textSize],
        ]
        for type in [
            "flowchart", "sequence", "gantt", "journey", "timeline", "class", "state", "er", "pie", "quadrantChart",
            "xyChart", "requirement", "architecture", "mindmap", "ishikawa", "treemap", "kanban", "gitGraph", "c4",
            "sankey",
            "packet", "block", "eventmodeling", "treeView", "radar", "usecase", "venn", "wardley-beta", "cynefin",
            "railroad", "json", "zenuml", "swimlane", "agentflow",
        ] {
            // The drawing has its own size. `DiagramPage` and the editors make it smaller where needed.
            options[type] = (details[type] ?? [:]).merging(["useMaxWidth": false]) { own, _ in own }
        }
        if !keepsOwnTheme {
            options["theme"] = "base"
            options["themeVariables"] = variables
        }
        return options
    }

    private var variables: [String: Any] {
        let (hues, tints, tintBorders) = (hues, tints, tintBorders)
        let note = hues[3].mixed(into: page, isDark ? 0.2 : 0.16), noteBorder = hues[3].mixed(into: page, 0.5)
        // Pairs and not a dictionary: two of the colors of a theme may be the same.
        let colors: [(color: DiagramColor, names: String)] = [
            (page, """
            background edgeLabelBackground sequenceNumberColor altSectionBkgColor rowOdd relationLabelBackground \
            quadrant3Fill pieStrokeColor pieOuterStrokeColor erMarkerFill
            """),
            (text, """
            primaryTextColor secondaryTextColor tertiaryTextColor textColor titleColor nodeTextColor noteTextColor \
            actorTextColor signalTextColor labelTextColor loopTextColor taskTextColor taskTextDarkColor critTextColor \
            taskTextOutsideColor transitionLabelColor stateLabelColor errorTextColor classText scaleLabelColor \
            pieTitleTextColor pieSectionTextColor pieLegendTextColor requirementTextColor relationLabelColor \
            commitLabelColor tagLabelColor quadrantPointTextFill quadrantXAxisTextFill quadrantYAxisTextFill \
            quadrantTitleFill quadrant1TextFill quadrant2TextFill quadrant3TextFill quadrant4TextFill vennSetTextColor \
            vennTitleTextColor
            """),
            (line, "lineColor arrowheadColor signalColor transitionColor relationColor"),
            (fill, """
            primaryColor actorBkg labelBoxBkgColor sectionBkgColor sectionBkgColor2 doneTaskBkgColor stateBkg \
            compositeTitleBackground requirementBackground commitLabelBackground
            """),
            (group, """
            secondaryColor tertiaryColor clusterBkg excludeBkgColor compositeBackground altBackground rowEven \
            quadrant2Fill quadrant4Fill
            """),
            (border, """
            primaryBorderColor secondaryBorderColor tertiaryBorderColor actorBorder labelBoxBorderColor \
            doneTaskBorderColor requirementBorderColor quadrantExternalBorderStrokeFill commitLineColor
            """),
            (faint, "clusterBorder actorLineColor gridColor quadrantInternalBorderStrokeFill"),
            (note, "noteBkgColor faceColor tagLabelBackground"),
            (noteBorder, "noteBorderColor tagLabelBorder"),
            (hues[0], "activeTaskBorderColor quadrantPointFill"),
            (tints[0], "activationBkgColor taskBkgColor quadrant1Fill"),
            (tintBorders[0], "activationBorderColor taskBorderColor"),
            (hues[0].mixed(into: page, 0.45), "activeTaskBkgColor"),
            (hues[7], "todayLineColor"),
            (tints[7], "critBkgColor errorBkgColor"),
            (tintBorders[7], "critBorderColor"),
        ]
        var values: [String: Any] = [
            "darkMode": isDark, "fontFamily": Self.typeface, "fontSize": "\(textSize)px",
            "pieTitleTextSize": "\(textSize + 2)px", "pieSectionTextSize": "\(textSize - 1)px",
            "pieLegendTextSize": "\(textSize - 1)px", "pieStrokeWidth": "2px", "pieOuterStrokeWidth": "0px",
            "pieOpacity": "1", "commitLabelFontSize": "\(textSize - 3)px", "tagLabelFontSize": "\(textSize - 3)px",
            "archEdgeWidth": 2, "archGroupBorderWidth": 1,
        ]
        for (color, names) in colors {
            for name in names.split(separator: " ") { values[String(name)] = color.hex }
        }
        for index in 0..<12 {
            values["cScale\(index)"] = tints[index % 8].hex
            values["cScaleLabel\(index)"] = text.hex
            values["cScaleInv\(index)"] = tintBorders[index % 8].hex
            values["cScalePeer\(index)"] = tintBorders[index % 8].hex
            values["pie\(index + 1)"] = hues[index % 8].hex
        }
        for index in 0..<8 {
            values["fillType\(index)"] = tints[index].hex
            values["git\(index)"] = hues[index].hex
            values["gitInv\(index)"] = hues[index].mixed(into: page, 0.4).hex
            values["gitBranchLabel\(index)"] = text.hex
            values["venn\(index + 1)"] = hues[index].hex
        }
        values["xyChart"] = [
            "backgroundColor": page.hex, "titleColor": text.hex, "legendTextColor": text.hex,
            "plotColorPalette": hues.map(\.hex).joined(separator: ","),
            "xAxisLabelColor": text.hex, "xAxisTitleColor": text.hex, "xAxisTickColor": border.hex,
            "xAxisLineColor": border.hex, "yAxisLabelColor": text.hex, "yAxisTitleColor": text.hex,
            "yAxisTickColor": border.hex, "yAxisLineColor": border.hex,
        ]
        values["packet"] = [
            "startByteColor": line.hex, "endByteColor": line.hex, "labelColor": text.hex, "titleColor": text.hex,
            "blockStrokeColor": border.hex, "blockFillColor": fill.hex, "byteFontSize": "\(textSize - 4)px",
            "labelFontSize": "\(textSize - 1)px", "titleFontSize": "\(textSize)px",
        ]
        values["radar"] = [
            "axisColor": border.hex, "axisStrokeWidth": 1, "axisLabelFontSize": textSize - 1, "curveOpacity": 0.2,
            "graticuleColor": line.hex, "graticuleOpacity": 0.06, "legendFontSize": textSize - 1,
        ] as [String: Any]
        values["treeView"] = [
            "labelColor": text.hex, "dirLabelColor": text.hex, "lineColor": border.hex, "descriptionColor": line.hex,
            "labelFontSize": "\(textSize)px",
        ]
        for (name, index) in [("Ui", 6), ("Processor", 4), ("ReadModel", 2), ("Command", 0), ("Event", 1)] {
            values["em\(name)Fill"] = tints[index].hex
            values["em\(name)Stroke"] = tintBorders[index].hex
        }
        values["emSwimlaneBackgroundOdd"] = group.hex
        values["emSwimlaneBackgroundStroke"] = faint.hex
        values["emSwimlaneLabelColor"] = text.hex
        values["emTextColor"] = text.hex
        values["cynefin"] = [
            "complexBg": tints[2].hex, "complicatedBg": tints[0].hex, "chaoticBg": tints[7].hex,
            "clearBg": tints[3].hex,
            "confusionBg": tints[6].hex, "boundaryColor": line.hex, "cliffColor": hues[7].hex, "arrowColor": line.hex,
            "textColor": text.hex, "labelColor": text.hex,
        ]
        values["railroad"] = [
            "terminalFill": tints[0].hex, "terminalStroke": tintBorders[0].hex, "terminalTextColor": text.hex,
            "nonTerminalFill": fill.hex, "nonTerminalStroke": border.hex, "nonTerminalTextColor": text.hex,
            "lineColor": line.hex, "markerFill": line.hex, "specialFill": tints[3].hex,
            "specialStroke": tintBorders[3].hex,
            "ruleNameColor": text.hex,
        ]
        return values
    }

    /// What Mermaid draws without asking the theme.
    var styleSheet: String {
        let perHue = hues.indices.map { index in
            """
            .radarCurve-\(index), .radarLegendBox-\(index) { fill: \(hues[index].hex); stroke: \(hues[index].hex); }
            .branchLabelBkg.label\(index) { fill: \(tints[index].hex); }
            .slice:nth-of-type(8n + \(index + 1)) { fill: \(hues[index].readableInk.hex); }
            .eventWrapper .section-\(index - 1) line { stroke: \(tintBorders[index].hex); }
            """
        }
        return """
        .edgeLabel rect { stroke: none; }
        .timeline-title { font-size: \(textSize + 2)px; }
        .activity-line { stroke: \(line.hex); stroke-width: 2px; }
        .activity .arrowhead, .lineWrapper .arrowhead { fill: \(line.hex); }
        .lineWrapper line { stroke: \(line.hex); stroke-width: 1px; }
        .task-line { stroke: \(faint.hex); }
        .journey-section rect, .task > rect { stroke: \(border.hex); }
        circle[class^="actor-"] { stroke: none; }
        .face { stroke: \(noteLine.hex); } .eye, .mouth { stroke: \(line.hex); } .eye { fill: \(line.hex); }
        .grid .tick text { font-size: \(textSize - 4)px; }
        .venn-area .label { fill: \(text.hex); font-size: \(textSize + 1)px; }
        .eventWrapper .node-bkg { fill: \(group.hex); } .eventWrapper text { fill: \(text.hex); }
        .radarGraticule { stroke: \(faint.hex); }
        \(perHue.joined(separator: "\n"))
        """
    }

    private var noteLine: DiagramColor { hues[3].mixed(into: page, 0.5) }
}
