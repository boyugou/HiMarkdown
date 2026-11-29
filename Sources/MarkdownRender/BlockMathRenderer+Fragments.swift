import PlatformKit
import MarkdownCore

public extension BlockMathRenderer {
    /// A laid-out fragment: its rendered drawing plus the vertical offset of
    /// its math axis (baseline-ish center) from the drawing's top, so fractions
    /// can vertically align operands on a shared axis.
    struct Fragment {
        let attributed: NSAttributedString?
        let image: PlatformImage?
        let size: CGSize
        /// Distance from the top of `size` down to the alignment axis.
        let axis: CGFloat

        func draw(at origin: CGPoint) {
            if let attributed {
                attributed.draw(at: origin)
            } else if let image {
                BlockMathRenderer.drawFragmentImage(image, at: origin)
            }
        }
    }

    /// Recursively lays out `chars` into a single composed fragment. Splits the
    /// run at each `\frac`, rendering the surrounding text as attributed runs
    /// and the fraction as a stacked sub-drawing, then concatenates them on a
    /// shared axis. Returns `nil` if a sub-fragment cannot be built.
    static func compose(_ chars: [Character], pointSize: CGFloat, color: PlatformColor) -> Fragment? {
        var fragments: [Fragment] = []
        var pending: [Character] = []
        var index = 0

        func flushPending() {
            guard !pending.isEmpty else { return }
            fragments.append(textFragment(String(pending), pointSize: pointSize, color: color))
            pending.removeAll()
        }

        while index < chars.count {
            if chars[index] == "\\" {
                let (name, after) = readCommandName(chars, from: index)
                if name == "frac" {
                    let (numerator, afterNum) = readGroup(chars, from: after)
                    let (denominator, afterDen) = readGroup(chars, from: afterNum)
                    flushPending()
                    guard let fraction = fractionFragment(
                        numerator: numerator, denominator: denominator,
                        pointSize: pointSize, color: color
                    ) else { return nil }
                    fragments.append(fraction)
                    index = afterDen
                    continue
                }
            }
            pending.append(chars[index])
            index += 1
        }
        flushPending()

        guard !fragments.isEmpty else {
            return textFragment("", pointSize: pointSize, color: color)
        }
        if fragments.count == 1 { return fragments[0] }
        return concatenate(fragments)
    }

    /// Renders a run of plain math text (symbols and scripts) via the shared
    /// inline renderer. Its axis is the vertical center of the drawing.
    static func textFragment(_ text: String, pointSize: CGFloat, color: PlatformColor) -> Fragment {
        let attributed = InlineMathRenderer.attributedString(forLatex: text, pointSize: pointSize, color: color)
        let measured = attributed.size()
        let size = CGSize(width: ceil(measured.width), height: ceil(max(measured.height, pointSize)))
        return Fragment(attributed: attributed, image: nil, size: size, axis: size.height / 2)
    }

    /// Stacks numerator over denominator with a centered horizontal bar; the
    /// axis sits on the bar so the fraction aligns with surrounding text.
    static func fractionFragment(
        numerator: String, denominator: String, pointSize: CGFloat, color: PlatformColor
    ) -> Fragment? {
        let scale = pointSize * 0.92
        guard let top = compose(Array(numerator), pointSize: scale, color: color),
              let bottom = compose(Array(denominator), pointSize: scale, color: color) else {
            return nil
        }
        let padding: CGFloat = 4
        let barGap: CGFloat = max(2, pointSize * 0.14)
        let barThickness: CGFloat = max(1, pointSize * 0.06)
        let width = max(top.size.width, bottom.size.width) + padding * 2
        let height = top.size.height + barGap + barThickness + barGap + bottom.size.height
        let barY = top.size.height + barGap + barThickness / 2

        let image = PlatformGraphics.image(size: CGSize(width: width, height: height)) { _ in
            top.draw(at: CGPoint(x: (width - top.size.width) / 2, y: 0))
            bottom.draw(at: CGPoint(x: (width - bottom.size.width) / 2, y: height - bottom.size.height))
            let bar = PlatformBezierPath()
            bar.lineWidth = barThickness
            color.setStroke()
            bar.move(to: CGPoint(x: padding * 0.5, y: barY))
            bar.line(to: CGPoint(x: width - padding * 0.5, y: barY))
            bar.stroke()
        }
        return Fragment(attributed: nil, image: image, size: image.size, axis: barY)
    }

    /// Lays fragments left to right, aligning each on the shared axis (the max
    /// of all fragment axes), and returns the combined fragment.
    static func concatenate(_ fragments: [Fragment]) -> Fragment {
        let axis = fragments.map(\.axis).max() ?? 0
        let below = fragments.map { $0.size.height - $0.axis }.max() ?? 0
        let height = axis + below
        let width = fragments.reduce(0) { $0 + $1.size.width }

        let image = PlatformGraphics.image(size: CGSize(width: ceil(width), height: ceil(height))) { _ in
            var x: CGFloat = 0
            for fragment in fragments {
                fragment.draw(at: CGPoint(x: x, y: axis - fragment.axis))
                x += fragment.size.width
            }
        }
        return Fragment(attributed: nil, image: image, size: image.size, axis: axis)
    }

    static func build(body: [Character], pointSize: CGFloat, color: PlatformColor) -> PlatformImage? {
        guard let fragment = compose(body, pointSize: pointSize, color: color), fragment.size.width > 0 else {
            return nil
        }
        if let attributed = fragment.attributed {
            return PlatformGraphics.image(size: fragment.size) { _ in
                attributed.draw(at: .zero)
            }
        }
        return fragment.image
    }

    /// Draws an `PlatformImage` with its top-left at `origin` in the current flipped
    /// context, at full opacity. `PlatformImage` exposes no single-point draw, so the
    /// destination rect is built from the image size.
    static func drawImage(_ image: PlatformImage, at origin: CGPoint) {
        #if canImport(AppKit)
        image.draw(
            at: origin,
            from: CGRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1.0
        )
        #else
        image.draw(in: CGRect(origin: origin, size: image.size))
        #endif
    }

    /// Draws a sub-fragment image honoring the current context's flip, so it
    /// composites in the same orientation as text fragments (which use
    /// `NSAttributedString.draw`, honoring the flip). Used when stacking and
    /// concatenating fragments; without this a fraction image placed next to
    /// text came out vertically mirrored relative to that text. The top-level
    /// draw of the finished image stays on the plain `drawImage` path.
    static func drawFragmentImage(_ image: PlatformImage, at origin: CGPoint) {
        #if canImport(AppKit)
        image.draw(
            in: CGRect(origin: origin, size: image.size),
            from: CGRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: nil
        )
        #else
        // UIGraphicsImageRenderer's context is already top-left, so a sub-fragment
        // image (baked the same way) composites upright with a plain draw(in:).
        image.draw(in: CGRect(origin: origin, size: image.size))
        #endif
    }

    static func readCommandName(_ chars: [Character], from start: Int) -> (String, Int) {
        var index = start + 1
        var name = ""
        while index < chars.count, chars[index].isLetter {
            name.append(chars[index])
            index += 1
        }
        return (name, index)
    }

    /// Reads a `{...}` group at `start`, returning brace-stripped contents and
    /// the index past the closing brace. Mirrors the inline renderer's reader.
    static func readGroup(_ chars: [Character], from start: Int) -> (String, Int) {
        guard start < chars.count, chars[start] == "{" else { return ("", start) }
        var depth = 0
        var index = start
        var content = ""
        while index < chars.count {
            let ch = chars[index]
            if ch == "{" {
                depth += 1
                if depth > 1 { content.append(ch) }
            } else if ch == "}" {
                depth -= 1
                if depth == 0 { return (content, index + 1) }
                content.append(ch)
            } else {
                content.append(ch)
            }
            index += 1
        }
        return (content, index)
    }
}
