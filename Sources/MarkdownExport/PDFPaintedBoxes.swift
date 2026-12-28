import CoreGraphics
import Foundation

/// The colored boxes that a PDF file paints, by their color. The layout probe
/// gives every element of interest a color of its own, so this says where on
/// which page the element is.
struct PDFPaintedBoxes {
    struct Box: Equatable {
        /// Counted from zero.
        let page: Int
        /// In the coordinates of the page, without the parts that are clipped.
        var rect: CGRect
    }

    private var byColor: [Int: [Box]] = [:]

    /// The boxes of the color 0xRRGGBB in the order they are painted.
    subscript(color: Int?) -> [Box] {
        color.flatMap { byColor[$0] } ?? []
    }

    init(document: CGPDFDocument) {
        for number in 1...max(1, document.numberOfPages) {
            guard let page = document.page(at: number) else { continue }
            let reader = PDFPaintReader(clip: page.getBoxRect(.mediaBox))
            reader.read(CGPDFContentStreamCreateWithPage(page))
            for (color, rect) in reader.painted {
                byColor[color, default: []].append(Box(page: number - 1, rect: rect))
            }
        }
    }
}

/// Follows the operators of a page that move, clip, color and fill shapes. Every
/// shape is taken as the rectangle around it, which is exact for the
/// backgrounds this is used for.
private final class PDFPaintReader {
    fileprivate struct State {
        var transform = CGAffineTransform.identity
        var clip: CGRect
        /// How many numbers a color has in the current color space.
        var components = 1
        var fill: Int?
    }

    private(set) var painted: [(color: Int, rect: CGRect)] = []
    fileprivate var state: State
    fileprivate var stack: [State] = []
    private var path = CGRect.null
    fileprivate var clipsToPath = false
    private var depth = 0
    private let operators: CGPDFOperatorTableRef?

    init(clip: CGRect) {
        state = State(clip: clip)
        operators = Self.makeOperators()
    }

    func read(_ content: CGPDFContentStreamRef) {
        defer { CGPDFContentStreamRelease(content) }
        guard let operators else { return }
        let scanner = CGPDFScannerCreate(content, operators, Unmanaged.passUnretained(self).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
    }

    deinit {
        if let operators { CGPDFOperatorTableRelease(operators) }
    }

    fileprivate func add(_ points: [CGFloat]) {
        for index in stride(from: 0, to: points.count - 1, by: 2) {
            let point = CGPoint(x: points[index], y: points[index + 1]).applying(state.transform)
            path = path.union(CGRect(origin: point, size: .zero))
        }
    }

    fileprivate func finishPath(fills: Bool) {
        if fills, let color = state.fill, !path.isNull {
            let visible = path.intersection(state.clip)
            if visible.width > 0, visible.height > 0 { painted.append((color, visible)) }
        }
        if clipsToPath { state.clip = path.isNull ? .zero : state.clip.intersection(path) }
        clipsToPath = false
        path = .null
    }

    fileprivate func setColorSpace(named name: UnsafePointer<CChar>, from scanner: CGPDFScannerRef) {
        state.fill = nil
        state.components = switch String(cString: name) {
        case "DeviceRGB": 3
        case "DeviceCMYK": 4
        default: Self.profileComponents(named: name, in: CGPDFScannerGetContentStream(scanner)) ?? 1
        }
    }

    /// The number of components of a color space that is defined by a profile, which
    /// is how WebKit writes its colors.
    private static func profileComponents(
        named name: UnsafePointer<CChar>, in content: CGPDFContentStreamRef
    ) -> Int? {
        var space: CGPDFArrayRef?
        var profile: CGPDFStreamRef?
        var count: CGPDFInteger = 0
        guard let object = CGPDFContentStreamGetResource(content, "ColorSpace", name),
              CGPDFObjectGetValue(object, .array, &space), let space,
              CGPDFArrayGetStream(space, 1, &profile), let profile,
              let dictionary = CGPDFStreamGetDictionary(profile),
              CGPDFDictionaryGetInteger(dictionary, "N", &count) else { return nil }
        return count
    }

    fileprivate func setFill(_ components: [CGFloat]) {
        guard components.count == 3 else { return state.fill = nil }
        state.fill = components.reduce(0) { $0 << 8 | Int(min(max($1, 0), 1) * 255 + 0.5) }
    }

    fileprivate func drawForm(named name: UnsafePointer<CChar>, from scanner: CGPDFScannerRef) {
        let content = CGPDFScannerGetContentStream(scanner)
        var stream: CGPDFStreamRef?
        guard depth < 8, let object = CGPDFContentStreamGetResource(content, "XObject", name),
              CGPDFObjectGetValue(object, .stream, &stream), let stream,
              let dictionary = CGPDFStreamGetDictionary(stream) else { return }
        var subtype: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype,
              String(cString: subtype) == "Form" else { return }
        let outer = (state, stack, path, clipsToPath)
        depth += 1
        (stack, path, clipsToPath) = ([], .null, false)
        if let matrix = Self.numbers(in: dictionary, key: "Matrix"), matrix.count == 6 {
            state.transform = transform(matrix).concatenating(state.transform)
        }
        if let box = Self.numbers(in: dictionary, key: "BBox"), box.count == 4 {
            let rect = CGRect(x: box[0], y: box[1], width: box[2] - box[0], height: box[3] - box[1])
            state.clip = state.clip.intersection(rect.standardized.applying(state.transform))
        }
        var resources: CGPDFDictionaryRef?
        CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources)
        read(CGPDFContentStreamCreateWithStream(stream, resources ?? dictionary, content))
        depth -= 1
        (state, stack, path, clipsToPath) = outer
    }

    private static func numbers(in dictionary: CGPDFDictionaryRef, key: String) -> [CGFloat]? {
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, key, &array), let array else { return nil }
        return (0..<CGPDFArrayGetCount(array)).compactMap { index in
            var number: CGPDFReal = 0
            return CGPDFArrayGetNumber(array, index, &number) ? number : nil
        }
    }

    private static func makeOperators() -> CGPDFOperatorTableRef? {
        guard let table = CGPDFOperatorTableCreate() else { return nil }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            guard let reader = reader(info) else { return }
            reader.stack.append(reader.state)
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            guard let reader = reader(info), let outer = reader.stack.popLast() else { return }
            reader.state = outer
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            let values = operands(6, scanner)
            guard values.count == 6, let reader = reader(info) else { return }
            reader.state.transform = transform(values).concatenating(reader.state.transform)
        }
        CGPDFOperatorTableSetCallback(table, "re") { scanner, info in
            let values = operands(4, scanner)
            guard values.count == 4 else { return }
            let (x, y, right, top) = (values[0], values[1], values[0] + values[2], values[1] + values[3])
            reader(info)?.add([x, y, right, y, x, top, right, top])
        }
        for name in ["m", "l"] {
            CGPDFOperatorTableSetCallback(table, name) { scanner, info in reader(info)?.add(operands(2, scanner)) }
        }
        CGPDFOperatorTableSetCallback(table, "c") { scanner, info in reader(info)?.add(operands(6, scanner)) }
        for name in ["v", "y"] {
            CGPDFOperatorTableSetCallback(table, name) { scanner, info in reader(info)?.add(operands(4, scanner)) }
        }
        for name in ["f", "F", "f*", "B", "B*", "b", "b*"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in reader(info)?.finishPath(fills: true) }
        }
        for name in ["S", "s", "n"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in reader(info)?.finishPath(fills: false) }
        }
        for name in ["W", "W*"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in reader(info)?.clipsToPath = true }
        }
        CGPDFOperatorTableSetCallback(table, "cs") { scanner, info in
            var name: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(scanner, &name), let name else { return }
            reader(info)?.setColorSpace(named: name, from: scanner)
        }
        for name in ["sc", "scn"] {
            CGPDFOperatorTableSetCallback(table, name) { scanner, info in
                guard let reader = reader(info) else { return }
                reader.setFill(operands(reader.state.components, scanner))
            }
        }
        CGPDFOperatorTableSetCallback(table, "rg") { scanner, info in
            guard let reader = reader(info) else { return }
            reader.state.components = 3
            reader.setFill(operands(3, scanner))
        }
        for name in ["g", "k"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in reader(info)?.state.fill = nil }
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            var name: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(scanner, &name), let name else { return }
            reader(info)?.drawForm(named: name, from: scanner)
        }
        return table
    }
}

// Callbacks of the scanner are C functions, which can only use what is in the file.

private func reader(_ info: UnsafeMutableRawPointer?) -> PDFPaintReader? {
    info.map { Unmanaged<PDFPaintReader>.fromOpaque($0).takeUnretainedValue() }
}

/// The operands of the current operator, in the order they are written. Asking for
/// more than there are makes Core Graphics log an error.
private func operands(_ count: Int, _ scanner: CGPDFScannerRef) -> [CGFloat] {
    var values: [CGFloat] = []
    var number: CGPDFReal = 0
    while values.count < count, CGPDFScannerPopNumber(scanner, &number) { values.append(number) }
    return values.reversed()
}

private func transform(_ values: [CGFloat]) -> CGAffineTransform {
    CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
}
