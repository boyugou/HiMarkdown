import Foundation

public enum LineEnding: String, Equatable, Sendable {
    case lf
    case crlf
    case cr
    case mixed
    case none

    public var stringValue: String? {
        switch self {
        case .lf:
            "\n"
        case .crlf:
            "\r\n"
        case .cr:
            "\r"
        case .mixed, .none:
            nil
        }
    }

    // CR and LF are single-byte ASCII in UTF-8 and cannot occur within a
    // multibyte scalar. Keep the original byte runs between line endings.
    private static func nextBreak(in bytes: UnsafeBufferPointer<UInt8>, from start: Int)
        -> (range: Range<Int>, style: LineEnding)? {
        var index = start
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "\n"):
                return (index..<index + 1, .lf)
            case UInt8(ascii: "\r"):
                if index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "\n") {
                    return (index..<index + 2, .crlf)
                }
                return (index..<index + 1, .cr)
            default:
                index += 1
            }
        }
        return nil
    }

    public static func detect(in text: String) -> LineEnding {
        var source = text
        return source.withUTF8 { bytes in
            if !bytes.contains(UInt8(ascii: "\r")) {
                return bytes.contains(UInt8(ascii: "\n")) ? .lf : .none
            }
            var detected = LineEnding.none
            var index = 0
            while let lineBreak = nextBreak(in: bytes, from: index) {
                if detected != .none, detected != lineBreak.style { return .mixed }
                detected = lineBreak.style
                index = lineBreak.range.upperBound
            }
            return detected
        }
    }

    public func normalizedTextForSaving(_ text: String) -> String {
        guard let replacement = stringValue else { return text }
        var source = text
        return source.withUTF8 { bytes in
            if self == .lf, !bytes.contains(UInt8(ascii: "\r")) { return text }
            var output: [UInt8] = []
            var copyFrom = 0
            var index = 0
            while let lineBreak = Self.nextBreak(in: bytes, from: index) {
                index = lineBreak.range.upperBound
                guard lineBreak.style != self else { continue }
                if copyFrom == 0 { output.reserveCapacity(bytes.count) }
                output.append(contentsOf: bytes[copyFrom..<lineBreak.range.lowerBound])
                output.append(contentsOf: replacement.utf8)
                copyFrom = index
            }
            guard copyFrom > 0 else { return text }
            output.append(contentsOf: bytes[copyFrom...])
            return String(decoding: output, as: UTF8.self)
        }
    }
}
