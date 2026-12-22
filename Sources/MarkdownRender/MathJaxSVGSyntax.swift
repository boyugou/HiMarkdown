import CoreGraphics
import Foundation

/// Reads the attribute values that MathJax writes in its SVG output.
enum MathJaxSVGSyntax {
    /// The leading number of a value, without its unit.
    static func number(_ value: String) -> CGFloat? {
        var scanner = NumberScanner(value)
        return scanner.next()
    }

    static func numbers(_ value: String) -> [CGFloat] {
        var scanner = NumberScanner(value)
        var result: [CGFloat] = []
        while let number = scanner.next() { result.append(number) }
        return result
    }

    static func rect(_ value: String) -> CGRect? {
        let parts = numbers(value)
        guard parts.count == 4 else { return nil }
        return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    static func points(_ value: String) -> [CGPoint] {
        let parts = numbers(value)
        return stride(from: 0, to: parts.count - 1, by: 2).map { CGPoint(x: parts[$0], y: parts[$0 + 1]) }
    }

    static func declarations(_ style: String) -> [String: String] {
        var result: [String: String] = [:]
        for declaration in style.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            result[parts[0].trimmingCharacters(in: .whitespaces)] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    static func transform(_ value: String) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        for function in value.split(separator: ")") {
            let parts = function.split(separator: "(", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let numbers = numbers(String(parts[1]))
            guard let first = numbers.first else { continue }
            let step: CGAffineTransform
            switch parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,")) {
            case "translate":
                step = CGAffineTransform(translationX: first, y: numbers.count > 1 ? numbers[1] : 0)
            case "scale":
                step = CGAffineTransform(scaleX: first, y: numbers.count > 1 ? numbers[1] : first)
            case "rotate":
                let center = numbers.count == 3 ? CGPoint(x: numbers[1], y: numbers[2]) : .zero
                step = CGAffineTransform(translationX: center.x, y: center.y)
                    .rotated(by: first * .pi / 180)
                    .translatedBy(x: -center.x, y: -center.y)
            case "matrix" where numbers.count == 6:
                step = CGAffineTransform(
                    a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5]
                )
            default:
                continue
            }
            result = step.concatenating(result)
        }
        return result
    }

    /// The path commands MathJax writes. Glyphs use absolute ones; arrows and
    /// long division also use a relative line and arc. Returns nil for anything
    /// else, so a new command is noticed.
    static func path(_ data: String) -> CGPath? {
        let path = CGMutablePath()
        var scanner = NumberScanner(data)
        var command: UInt8 = 0
        var control: CGPoint?
        func point(_ scanner: inout NumberScanner) -> CGPoint? {
            guard let x = scanner.next(), let y = scanner.next() else { return nil }
            return CGPoint(x: x, y: y)
        }
        while let next = scanner.command(after: command) {
            command = next
            let current = path.isEmpty ? .zero : path.currentPoint
            var newControl: CGPoint?
            switch command {
            case UInt8(ascii: "M"):
                guard let end = point(&scanner) else { return nil }
                path.move(to: end)
                // Further pairs after a move are lines.
                command = UInt8(ascii: "L")
            case UInt8(ascii: "L"):
                guard let end = point(&scanner) else { return nil }
                path.addLine(to: end)
            case UInt8(ascii: "l"):
                guard let step = point(&scanner) else { return nil }
                path.addLine(to: CGPoint(x: current.x + step.x, y: current.y + step.y))
            case UInt8(ascii: "a"):
                guard let radii = point(&scanner), let rotation = scanner.next(), rotation == 0,
                      let large = scanner.next(), let sweep = scanner.next(),
                      let step = point(&scanner) else { return nil }
                addArc(to: path, step: step, radii: radii, isLarge: large != 0, isSweep: sweep != 0)
            case UInt8(ascii: "H"):
                guard let x = scanner.next() else { return nil }
                path.addLine(to: CGPoint(x: x, y: current.y))
            case UInt8(ascii: "V"):
                guard let y = scanner.next() else { return nil }
                path.addLine(to: CGPoint(x: current.x, y: y))
            case UInt8(ascii: "Q"):
                guard let middle = point(&scanner), let end = point(&scanner) else { return nil }
                path.addQuadCurve(to: end, control: middle)
                newControl = middle
            case UInt8(ascii: "T"):
                guard let end = point(&scanner) else { return nil }
                let middle = control.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                path.addQuadCurve(to: end, control: middle)
                newControl = middle
            case UInt8(ascii: "C"):
                guard let first = point(&scanner), let second = point(&scanner),
                      let end = point(&scanner) else { return nil }
                path.addCurve(to: end, control1: first, control2: second)
            case UInt8(ascii: "Z"):
                path.closeSubpath()
            default:
                return nil
            }
            control = newControl
        }
        return path
    }

    /// An SVG arc without rotation, drawn as part of a circle that is stretched
    /// to the two radii.
    private static func addArc(to path: CGMutablePath, step: CGPoint, radii: CGPoint, isLarge: Bool, isSweep: Bool) {
        let start = path.currentPoint
        guard radii.x > 0, radii.y > 0, step != .zero else {
            path.addLine(to: CGPoint(x: start.x + step.x, y: start.y + step.y))
            return
        }
        // Half the chord on the unit circle. The radii grow when they are too
        // short to reach the end.
        let half = CGPoint(x: step.x / radii.x / 2, y: step.y / radii.y / 2)
        let length = hypot(half.x, half.y)
        let growth = max(1, length)
        let chord = CGPoint(x: half.x / growth, y: half.y / growth)
        let distance = sqrt(max(0, 1 - pow(length / growth, 2)))
        let side: CGFloat = isLarge == isSweep ? -1 : 1
        let unit = CGPoint(x: chord.x * growth / length, y: chord.y * growth / length)
        let center = CGPoint(x: chord.x + side * unit.y * distance, y: chord.y - side * unit.x * distance)
        path.addArc(
            center: center,
            radius: 1,
            startAngle: atan2(-center.y, -center.x),
            endAngle: atan2(2 * chord.y - center.y, 2 * chord.x - center.x),
            clockwise: !isSweep,
            transform: CGAffineTransform(
                a: radii.x * growth, b: 0, c: 0, d: radii.y * growth, tx: start.x, ty: start.y
            )
        )
    }

    private struct NumberScanner {
        private let bytes: [UInt8]
        private var index = 0

        init(_ string: String) { bytes = Array(string.utf8) }

        private mutating func skipSeparators() {
            while index < bytes.count,
                  bytes[index] == 0x20 || bytes[index] == 0x2C || bytes[index] == 0x0A { index += 1 }
        }

        /// The next command letter, or `previous` again when numbers follow
        /// without one. Nil at the end.
        mutating func command(after previous: UInt8) -> UInt8? {
            skipSeparators()
            guard index < bytes.count else { return nil }
            let byte = bytes[index]
            guard (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) else {
                // Numbers cannot follow a closed path, and nothing would be read.
                return previous == UInt8(ascii: "Z") ? 0 : previous
            }
            index += 1
            return byte
        }

        mutating func next() -> CGFloat? {
            skipSeparators()
            var position = index
            var isNegative = false
            if position < bytes.count, bytes[position] == 0x2D || bytes[position] == 0x2B {
                isNegative = bytes[position] == 0x2D
                position += 1
            }
            var value = 0.0
            var digits = 0
            while position < bytes.count, (0x30...0x39).contains(bytes[position]) {
                value = value * 10 + Double(bytes[position] - 0x30)
                digits += 1
                position += 1
            }
            if position < bytes.count, bytes[position] == 0x2E {
                position += 1
                var place = 0.1
                while position < bytes.count, (0x30...0x39).contains(bytes[position]) {
                    value += Double(bytes[position] - 0x30) * place
                    place /= 10
                    digits += 1
                    position += 1
                }
            }
            guard digits > 0 else { return nil }
            index = position
            return CGFloat(isNegative ? -value : value)
        }
    }
}
