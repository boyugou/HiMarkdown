import Foundation

extension MarkdownRTFExporter {
    /// Escapes a plain-text string into an RTF-safe run body.
    ///
    /// RTF is a 7-bit ASCII format with control words introduced by `\`, and
    /// groups delimited by `{`/`}`. Those three characters are escaped as `\\`,
    /// `\{`, `\}`. Every other ASCII printable passes through verbatim.
    ///
    /// Any scalar outside the printable ASCII range is emitted via the `\uN?`
    /// control word, where `N` is the signed 16-bit value of a UTF-16 code unit
    /// (a reader that does not understand `\u` falls back to the trailing `?`).
    /// Scalars beyond the Basic Multilingual Plane (> U+FFFF, e.g. most emoji)
    /// decompose into a UTF-16 surrogate pair, so they emit two `\uN?` words.
    /// The signed form is required: RTF treats the parameter as a 16-bit signed
    /// integer, so a code unit `>= 0x8000` is emitted as `value - 0x10000`.
    static func escapeText(_ string: String) -> String {
        var output = String()
        output.reserveCapacity(string.utf8.count)
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\\":
                output += "\\\\"
            case "{":
                output += "\\{"
            case "}":
                output += "\\}"
            case "\n", "\r":
                // A literal newline inside run text is structural elsewhere;
                // callers that want a visible break emit `\line` themselves.
                // Here it is dropped so stray source newlines never break the
                // RTF token stream.
                break
            default:
                let value = scalar.value
                if value >= 0x20 && value < 0x7F {
                    output.unicodeScalars.append(scalar)
                } else {
                    output += unicodeEscape(scalar)
                }
            }
        }
        return output
    }

    /// Emits one Unicode scalar as one or two `\uN?` control words. BMP scalars
    /// map to a single signed-16-bit word; supplementary scalars decompose into
    /// a high/low UTF-16 surrogate pair, each emitted as its own `\uN?`.
    private static func unicodeEscape(_ scalar: Unicode.Scalar) -> String {
        let value = scalar.value
        if value <= 0xFFFF {
            return controlWord(forCodeUnit: UInt16(value))
        }
        let adjusted = value - 0x10000
        let high = UInt16(0xD800 + (adjusted >> 10))
        let low = UInt16(0xDC00 + (adjusted & 0x3FF))
        return controlWord(forCodeUnit: high) + controlWord(forCodeUnit: low)
    }

    /// `\uN?` for a single UTF-16 code unit, where `N` is the unit reinterpreted
    /// as a signed 16-bit integer (values `>= 0x8000` become negative).
    private static func controlWord(forCodeUnit unit: UInt16) -> String {
        let signed = Int(Int16(bitPattern: unit))
        return "\\u\(signed)?"
    }
}
