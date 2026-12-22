import CoreText
import Foundation
import PlatformKit

/// A MathJax SVG as drawing commands, so formulas stay sharp at any scale and
/// need no SVG decoder or web view.
///
/// It covers what MathJax's SVG output writes rather than SVG in general, plus
/// the few rules of MathJax's stylesheet that the output relies on (table
/// lines, dashes and error text). Nothing in it changes after it is made, and
/// Core Graphics paths and colors can be read from any thread.
struct MathJaxSVGDrawing: @unchecked Sendable {
    enum Paint: Equatable {
        case none
        /// The color of the text around the formula.
        case text
        case color(CGColor)
    }

    struct Style {
        var fill = Paint.text
        var stroke = Paint.text
        var lineWidth: CGFloat = 0
        var dash: [CGFloat] = []
        var cap = CGLineCap.butt
    }

    enum Content {
        case path(CGPath)
        case text(String, size: CGFloat)
    }

    struct Element {
        let content: Content
        let transform: CGAffineTransform
        let clip: CGRect?
        let style: Style

        /// The area a shape paints, or a null rectangle when it paints nothing.
        var inkBounds: CGRect {
            guard case let .path(path) = content else { return .null }
            let isStroked = style.lineWidth > 0 && style.stroke != .none
            guard isStroked || style.fill != .none, !path.isEmpty else { return .null }
            let outset = isStroked ? style.lineWidth / 2 : 0
            let ink = path.boundingBoxOfPath.insetBy(dx: -outset, dy: -outset).applying(transform)
            return clip.map { ink.intersection($0) } ?? ink
        }
    }

    /// Everything the formula draws, and at least the box MathJax gives it.
    /// Slanted letters reach outside that box.
    let bounds: CGRect
    /// The y position of the baseline.
    let baseline: CGFloat
    /// The drawing's own units in one `ex`.
    let unitsPerEx: CGFloat
    let elements: [Element]
    /// Element names the parser met and could not draw.
    let unsupported: Set<String>

    init?(svg: String, outlines: MathJaxOutlineCache = MathJaxOutlineCache()) {
        guard let start = svg.range(of: "<svg"),
              let end = svg.range(of: "</svg>", options: .backwards) else { return nil }
        let builder = MathJaxSVGDrawingBuilder(outlines: outlines)
        let parser = XMLParser(data: Data(svg[start.lowerBound..<end.upperBound].utf8))
        parser.delegate = builder
        guard parser.parse(), builder.unitsPerEx > 0 else { return nil }
        unitsPerEx = builder.unitsPerEx
        baseline = (builder.size.height - builder.depth) * builder.unitsPerEx
        let box = CGRect(
            x: 0,
            y: 0,
            width: builder.size.width * builder.unitsPerEx,
            height: builder.size.height * builder.unitsPerEx
        )
        bounds = builder.elements.reduce(box) { $0.union($1.inkBounds) }
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        elements = builder.elements
        unsupported = builder.unsupported
    }

    /// Draws with the top left corner of MathJax's box at the origin of a
    /// context whose y axis points down.
    func draw(in context: CGContext, scale: CGFloat, textColor: CGColor) {
        func resolved(_ paint: Paint) -> CGColor? {
            switch paint {
            case .none: nil
            case .text: textColor
            case let .color(color): color
            }
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: scale, y: scale)
        for element in elements {
            context.saveGState()
            defer { context.restoreGState() }
            if let clip = element.clip { context.clip(to: clip) }
            context.concatenate(element.transform)
            let fill = resolved(element.style.fill)
            switch element.content {
            case let .path(path):
                if let fill {
                    context.setFillColor(fill)
                    context.addPath(path)
                    context.fillPath()
                }
                if element.style.lineWidth > 0, let stroke = resolved(element.style.stroke) {
                    context.setStrokeColor(stroke)
                    context.setLineWidth(element.style.lineWidth)
                    context.setLineCap(element.style.cap)
                    context.setLineDash(phase: 0, lengths: element.style.dash)
                    context.addPath(path)
                    context.strokePath()
                }
            case let .text(string, size):
                guard let fill else { continue }
                let attributes: [CFString: Any] = [
                    kCTFontAttributeName: PlatformFont.systemFont(ofSize: size) as CTFont,
                    kCTForegroundColorAttributeName: fill
                ]
                guard let text = CFAttributedStringCreate(nil, string as CFString, attributes as CFDictionary)
                else { continue }
                // Glyphs are drawn with y up. SVG text has y down.
                context.scaleBy(x: 1, y: -1)
                context.textMatrix = .identity
                context.textPosition = .zero
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
        }
    }
}

/// The outlines of MathJax's letters, which formulas share.
final class MathJaxOutlineCache {
    private var paths: [String: CGPath] = [:]

    func path(_ data: String) -> CGPath? {
        if let path = paths[data] { return path }
        let path = MathJaxSVGSyntax.path(data)
        paths[data] = path
        return path
    }
}

/// Collects the drawing commands while `XMLParser` walks the SVG.
private final class MathJaxSVGDrawingBuilder: NSObject, XMLParserDelegate {
    private struct State {
        var name = ""
        var node = ""
        var transform = CGAffineTransform.identity
        var clip: CGRect?
        var viewport = CGSize.zero
        var style = MathJaxSVGDrawing.Style()
        var fontSize: CGFloat = 0
        var isHidden = false
    }

    private(set) var size = CGSize.zero
    private(set) var depth: CGFloat = 0
    private(set) var unitsPerEx: CGFloat = 1
    private(set) var elements: [MathJaxSVGDrawing.Element] = []
    private(set) var unsupported: Set<String> = []
    private let outlines: MathJaxOutlineCache
    private var stack: [State] = []
    private var text = ""

    init(outlines: MathJaxOutlineCache) { self.outlines = outlines }

    /// MathJax lays a full-width table out for an `ex` of 8 pixels.
    private static let pixelsPerEx: CGFloat = 8

    func parser(
        _: XMLParser,
        didStartElement name: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes: [String: String]
    ) {
        let parent = stack.last
        var state = parent ?? State()
        state.name = name
        state.node = attributes["data-mml-node"] ?? ""
        if let transform = attributes["transform"] {
            state.transform = MathJaxSVGSyntax.transform(transform).concatenating(state.transform)
        }
        applyStyle(attributes, parentNode: parent?.node, to: &state)
        func number(_ key: String) -> CGFloat { attributes[key].flatMap(MathJaxSVGSyntax.number) ?? 0 }

        switch name {
        case "svg":
            if parent == nil { openRoot(attributes, state: &state) } else { openViewport(attributes, state: &state) }
        case "g", "a":
            break
        case "title":
            state.isHidden = true
        case "path":
            if let data = attributes["d"], !data.isEmpty {
                // Only a letter has a character code and is worth keeping.
                let path = attributes["data-c"] == nil ? MathJaxSVGSyntax.path(data) : outlines.path(data)
                if let path { add(.path(path), state) } else { unsupported.insert("path data") }
            }
        case "rect":
            let rect = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
            let radius = min(number("rx"), rect.width / 2, rect.height / 2)
            add(.path(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)), state)
        case "line":
            let path = CGMutablePath()
            path.move(to: CGPoint(x: number("x1"), y: number("y1")))
            path.addLine(to: CGPoint(x: number("x2"), y: number("y2")))
            add(.path(path), state)
        case "polygon":
            let path = CGMutablePath()
            path.addLines(between: MathJaxSVGSyntax.points(attributes["points"] ?? ""))
            path.closeSubpath()
            add(.path(path), state)
        case "ellipse":
            let radii = CGSize(width: number("rx"), height: number("ry"))
            add(.path(CGPath(ellipseIn: CGRect(
                x: number("cx") - radii.width,
                y: number("cy") - radii.height,
                width: radii.width * 2,
                height: radii.height * 2
            ), transform: nil)), state)
        case "text":
            text = ""
            state.fontSize = number("font-size")
        default:
            unsupported.insert(name)
            state.isHidden = true
        }
        stack.append(state)
    }

    func parser(_: XMLParser, foundCharacters string: String) {
        if stack.last?.name == "text" { text += string }
    }

    func parser(_: XMLParser, didEndElement _: String, namespaceURI _: String?, qualifiedName _: String?) {
        guard let state = stack.popLast(), state.name == "text", !text.isEmpty else { return }
        add(.text(text, size: state.fontSize), state)
    }

    private func add(_ content: MathJaxSVGDrawing.Content, _ state: State) {
        guard !state.isHidden else { return }
        elements.append(.init(content: content, transform: state.transform, clip: state.clip, style: state.style))
    }

    private func applyStyle(_ attributes: [String: String], parentNode: String?, to state: inout State) {
        if state.node == "merror" { state.style.fill = .color(MathJaxSVGColor.error) }
        let css = attributes["style"].map(MathJaxSVGSyntax.declarations) ?? [:]
        func value(_ key: String) -> String? { css[key] ?? attributes[key] }
        if let color = css["color"] {
            state.style.fill = MathJaxSVGColor.paint(color)
            state.style.stroke = state.style.fill
        }
        if let fill = value("fill") { state.style.fill = MathJaxSVGColor.paint(fill) }
        if let stroke = value("stroke") { state.style.stroke = MathJaxSVGColor.paint(stroke) }
        if let width = value("stroke-width").flatMap(MathJaxSVGSyntax.number) { state.style.lineWidth = width }
        if let dash = value("stroke-dasharray") { state.style.dash = MathJaxSVGSyntax.numbers(dash) }
        switch value("stroke-linecap") {
        case "round": state.style.cap = .round
        case "square": state.style.cap = .square
        default: break
        }
        if attributes["data-line"] != nil || attributes["data-frame"] != nil {
            state.style.fill = .none
            state.style.lineWidth = 70
        }
        if attributes["data-background"] != nil, parentNode == "merror" { state.style.fill = .none }
        switch attributes["class"] {
        case "mjx-dashed": state.style.dash = [140]
        case "mjx-dotted":
            state.style.dash = [0, 140]
            state.style.cap = .round
        default: break
        }
    }

    private func openRoot(_ attributes: [String: String], state: inout State) {
        let css = MathJaxSVGSyntax.declarations(attributes["style"] ?? "")
        func ex(_ value: String?) -> CGFloat? {
            guard let value, value.hasSuffix("ex") else { return nil }
            return MathJaxSVGSyntax.number(value)
        }
        // A formula with its own number fills the column. Its smallest width
        // holds the formula and the number.
        size = CGSize(
            width: ex(attributes["width"]) ?? ex(css["min-width"]) ?? 0,
            height: ex(attributes["height"]) ?? 0
        )
        depth = max(0, -(ex(css["vertical-align"]) ?? 0))
        if let box = attributes["viewBox"].flatMap(MathJaxSVGSyntax.rect) {
            // The longer side is the more exact one. Either can be zero.
            unitsPerEx = box.width > box.height ? box.width / size.width : box.height / size.height
            guard unitsPerEx.isFinite else {
                unitsPerEx = 0
                return
            }
            state.viewport = box.size
            state.transform = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        } else {
            unitsPerEx = Self.pixelsPerEx
            state.viewport = CGSize(width: size.width * unitsPerEx, height: size.height * unitsPerEx)
        }
    }

    private func openViewport(_ attributes: [String: String], state: inout State) {
        func length(_ key: String, whole: CGFloat) -> CGFloat {
            guard let value = attributes[key], !value.hasSuffix("%") else { return whole }
            return MathJaxSVGSyntax.number(value) ?? whole
        }
        let frame = CGRect(
            x: length("x", whole: 0),
            y: length("y", whole: 0),
            width: length("width", whole: state.viewport.width),
            height: length("height", whole: state.viewport.height)
        )
        let clip = frame.applying(state.transform)
        state.clip = state.clip.map { $0.intersection(clip) } ?? clip
        guard let box = attributes["viewBox"].flatMap(MathJaxSVGSyntax.rect), box.width > 0, box.height > 0 else {
            state.viewport = frame.size
            state.transform = CGAffineTransform(translationX: frame.minX, y: frame.minY).concatenating(state.transform)
            return
        }
        let scale = min(frame.width / box.width, frame.height / box.height)
        let alignment = attributes["preserveAspectRatio"] ?? ""
        let x: CGFloat = alignment.hasPrefix("xMin") ? 0 : alignment.hasPrefix("xMax") ? 1 : 0.5
        state.viewport = box.size
        state.transform = CGAffineTransform(
            a: scale, b: 0, c: 0, d: scale,
            tx: frame.minX + (frame.width - box.width * scale) * x - box.minX * scale,
            ty: frame.minY + (frame.height - box.height * scale) / 2 - box.minY * scale
        ).concatenating(state.transform)
    }
}
