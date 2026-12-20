import Foundation
import MarkdownCore

/// File decoding shared by the document, Shortcuts and the Share extension.
struct MarkdownFileEncoding {
    let bom: [UInt8]
    let encoding: String.Encoding
    static let utf8 = MarkdownFileEncoding(bom: [], encoding: .utf8)

    /// Decodes file bytes to a String, honoring a leading UTF-8 / UTF-16 / UTF-32
    /// byte-order mark (stripped from the result), else decoding as strict UTF-8.
    /// Returns nil for bytes invalid in the detected (or default UTF-8) encoding so
    /// the caller fails closed rather than substituting U+FFFD. The 4-byte UTF-32
    /// BOMs are tested before the 2-byte UTF-16 ones (UTF-32 LE `FF FE 00 00`
    /// shares its first two bytes with UTF-16 LE `FF FE`).
    static func decode(_ data: Data) -> (text: String, encoding: MarkdownFileEncoding)? {
        let boms: [(prefix: [UInt8], encoding: String.Encoding)] = [
            ([0xEF, 0xBB, 0xBF], .utf8),
            ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
            ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
            ([0xFF, 0xFE], .utf16LittleEndian),
            ([0xFE, 0xFF], .utf16BigEndian)
        ]
        for (prefix, encoding) in boms where data.starts(with: prefix) {
            guard let text = MarkdownUnicodeDecoder.decodeBody(data.dropFirst(prefix.count), as: encoding)
            else { return nil }
            return (text, MarkdownFileEncoding(bom: prefix, encoding: encoding))
        }
        guard let text = MarkdownUnicodeDecoder.decodeBody(data, as: .utf8) else { return nil }
        return (text, .utf8)
    }
}
