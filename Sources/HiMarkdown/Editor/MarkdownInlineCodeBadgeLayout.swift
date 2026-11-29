import AppKit

enum MarkdownInlineCodeBadgeLayout {
    struct CornerStyle: Equatable {
        let roundsLeading: Bool
        let roundsTrailing: Bool
    }

    static let horizontalPadding: CGFloat = 1
    static let verticalPadding: CGFloat = 2
    static let cornerRadius: CGFloat = 4

    static func badgeRect(for enclosingRect: NSRect, textContainerOrigin: NSPoint) -> NSRect {
        var badge = enclosingRect
        badge.origin.x += textContainerOrigin.x
        badge.origin.y += textContainerOrigin.y
        return badge.insetBy(dx: -horizontalPadding, dy: 0)
    }

    static func badgeRect(
        forGlyphRect glyphRect: NSRect,
        baselineY: CGFloat,
        font: NSFont,
        textContainerOrigin: NSPoint
    ) -> NSRect {
        let ascender = max(font.ascender, font.pointSize * 0.7)
        let descender = min(font.descender, -font.pointSize * 0.18)
        let typographicTop = baselineY - ascender - verticalPadding
        let typographicHeight = ascender - descender + 2 * verticalPadding
        return NSRect(
            x: glyphRect.minX + textContainerOrigin.x - horizontalPadding,
            y: typographicTop,
            width: glyphRect.width + 2 * horizontalPadding,
            height: typographicHeight
        )
    }

    static func cornerStyle(fragmentIndex _: Int, fragmentCount _: Int) -> CornerStyle {
        CornerStyle(roundsLeading: true, roundsTrailing: true)
    }

    static func badgePath(for rect: NSRect, cornerStyle: CornerStyle) -> NSBezierPath {
        let radius = min(cornerRadius, rect.width / 2, rect.height / 2)
        guard radius > 0 else {
            return NSBezierPath(rect: rect)
        }
        guard cornerStyle.roundsLeading || cornerStyle.roundsTrailing else {
            return NSBezierPath(rect: rect)
        }
        guard cornerStyle.roundsLeading != cornerStyle.roundsTrailing else {
            return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        }

        let path = NSBezierPath()
        if cornerStyle.roundsLeading {
            path.move(to: NSPoint(x: rect.minX + radius, y: rect.minY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.minY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
            path.line(to: NSPoint(x: rect.minX + radius, y: rect.maxY))
            path.appendArc(
                withCenter: NSPoint(x: rect.minX + radius, y: rect.maxY - radius),
                radius: radius,
                startAngle: 90,
                endAngle: 180
            )
            path.line(to: NSPoint(x: rect.minX, y: rect.minY + radius))
            path.appendArc(
                withCenter: NSPoint(x: rect.minX + radius, y: rect.minY + radius),
                radius: radius,
                startAngle: 180,
                endAngle: 270
            )
        } else {
            path.move(to: NSPoint(x: rect.minX, y: rect.minY))
            path.line(to: NSPoint(x: rect.maxX - radius, y: rect.minY))
            path.appendArc(
                withCenter: NSPoint(x: rect.maxX - radius, y: rect.minY + radius),
                radius: radius,
                startAngle: 270,
                endAngle: 360
            )
            path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - radius))
            path.appendArc(
                withCenter: NSPoint(x: rect.maxX - radius, y: rect.maxY - radius),
                radius: radius,
                startAngle: 0,
                endAngle: 90
            )
            path.line(to: NSPoint(x: rect.minX, y: rect.maxY))
        }
        path.close()
        return path
    }
}
