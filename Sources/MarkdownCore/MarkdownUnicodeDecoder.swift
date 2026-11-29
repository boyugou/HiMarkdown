import Foundation

/// Decodes the body after the file reader has consumed its encoding signature.
/// Foundation's UTF-8 reader also strips a leading U+FEFF from the body, and
/// its UTF-16/32 readers can silently discard trailing partial code units.
public enum MarkdownUnicodeDecoder {
    public static func decodeBody(_ data: Data, as encoding: String.Encoding) -> String? {
        switch encoding {
        case .utf8:
            return String(validating: data, as: UTF8.self)
        case .utf16LittleEndian, .utf16BigEndian:
            guard data.count.isMultiple(of: 2) else { return nil }
        case .utf32LittleEndian, .utf32BigEndian:
            guard data.count.isMultiple(of: 4) else { return nil }
        default:
            return nil
        }
        return String(data: data, encoding: encoding)
    }
}
