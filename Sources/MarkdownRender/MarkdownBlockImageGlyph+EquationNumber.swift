import PlatformKit

public extension MarkdownBlockImageGlyph {
    private static var equationNumberFont: PlatformFont { .systemFont(ofSize: 13) }

    /// The width a number takes at the right edge of the column, with the gap
    /// between it and the formula.
    internal static func equationNumberWidth(_ number: Int) -> CGFloat {
        ceil(("(\(number))" as NSString).size(withAttributes: [.font: equationNumberFont]).width) + 12
    }

    /// The left edge of the block in a column. A formula is centered, and moves
    /// to the left when it would run into its number.
    func originX(width: CGFloat, left: CGFloat, right: CGFloat, startsAtRight: Bool = false) -> CGFloat {
        guard alignment == .center else { return startsAtRight ? right - width : left }
        let centered = left + (right - left - width) / 2
        let limit = right - width - (equationNumber.map(Self.equationNumberWidth) ?? 0)
        return max(left, min(centered, limit))
    }

    /// Draws the number at the right edge of the column, level with the middle
    /// of the formula. A formula that shows its own number has none.
    func drawEquationNumber(rightEdge: CGFloat, beside rect: CGRect) {
        guard let equationNumber, let equationNumberColor else { return }
        let label = "(\(equationNumber))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.equationNumberFont,
            .foregroundColor: equationNumberColor
        ]
        let size = label.size(withAttributes: attributes)
        label.draw(at: CGPoint(x: rightEdge - size.width, y: rect.midY - size.height / 2), withAttributes: attributes)
    }
}
