import Foundation
import MarkdownCore

/// Text encodings Hi Markdown reads and writes. UTF-8 is the default; the others
/// are detected by an unambiguous byte-order mark so no heuristic guessing is
/// involved, and the detected encoding is preserved on save so a file's bytes
/// are not silently re-encoded.
enum TextEncoding: Equatable, Sendable {
    case utf8
    case utf8BOM
    case utf16LE
    case utf16BE

    enum DecodeError: Error, Equatable, LocalizedError {
        case unsupportedEncoding

        var errorDescription: String? {
            switch self {
            case .unsupportedEncoding:
                return "Hi Markdown can open UTF-8 (including with BOM) and UTF-16 (with BOM) Markdown files. Convert this file to UTF-8 and try again."
            }
        }
    }

    private static let utf8BOMBytes = Data([0xEF, 0xBB, 0xBF])
    private static let utf16LEBOMBytes = Data([0xFF, 0xFE])
    private static let utf16BEBOMBytes = Data([0xFE, 0xFF])
    private static let utf32LEBOMBytes = Data([0xFF, 0xFE, 0x00, 0x00])

    /// Decodes file `data`, detecting the encoding from a leading BOM. Falls back
    /// to UTF-8 with no BOM, and throws `unsupportedEncoding` when the bytes are
    /// not valid in any supported encoding.
    static func decode(_ data: Data) throws -> (text: String, encoding: TextEncoding) {
        if data.starts(with: utf8BOMBytes) {
            return (try decodeBody(data.dropFirst(utf8BOMBytes.count), as: .utf8), .utf8BOM)
        }
        // UTF-32 LE shares the UTF-16 LE BOM prefix, so rule it out explicitly
        // (rather than mis-read a UTF-32 file as UTF-16) before the UTF-16 check.
        if data.starts(with: utf16LEBOMBytes), !data.starts(with: utf32LEBOMBytes) {
            return (try decodeBody(data.dropFirst(utf16LEBOMBytes.count), as: .utf16LittleEndian), .utf16LE)
        }
        if data.starts(with: utf16BEBOMBytes) {
            return (try decodeBody(data.dropFirst(utf16BEBOMBytes.count), as: .utf16BigEndian), .utf16BE)
        }
        return (try decodeBody(data, as: .utf8), .utf8)
    }

    private static func decodeBody(_ body: Data, as encoding: String.Encoding) throws -> String {
        guard let text = MarkdownUnicodeDecoder.decodeBody(body, as: encoding) else {
            throw DecodeError.unsupportedEncoding
        }
        return text
    }

    enum EncodeError: Error {
        /// `String.data(using:)` returned nil for a UTF-16 target. Throwing
        /// (rather than substituting empty `Data`) ensures a save never silently
        /// truncates the file to an empty document on an encode failure.
        case encodingFailed
    }

    /// Re-encodes `text` in this encoding, writing the matching BOM first so the
    /// file keeps the encoding it was opened with. Throws `EncodeError` rather
    /// than ever producing a body-less result, so a failed encode aborts the
    /// save instead of overwriting the file with just a BOM.
    func encodedData(for text: String) throws -> Data {
        switch self {
        case .utf8:
            return Data(text.utf8)
        case .utf8BOM:
            return Self.utf8BOMBytes + Data(text.utf8)
        case .utf16LE:
            guard let body = text.data(using: .utf16LittleEndian) else { throw EncodeError.encodingFailed }
            return Self.utf16LEBOMBytes + body
        case .utf16BE:
            guard let body = text.data(using: .utf16BigEndian) else { throw EncodeError.encodingFailed }
            return Self.utf16BEBOMBytes + body
        }
    }
}

extension TextEncoding {
    /// Some apps attach the name of the encoding to a file and later believe it. It
    /// is wrong once a file in another encoding has been saved as Unicode.
    func removeOtherEncodingName(from file: URL) {
        let attribute = "com.apple.TextEncoding"
        var bytes = [UInt8](repeating: 0, count: 128)
        let count = getxattr(file.path, attribute, &bytes, bytes.count, 0, 0)
        guard count > 0 else { return }
        let name = String(decoding: bytes.prefix(count), as: UTF8.self).lowercased()
        guard self != .utf8 || !name.hasPrefix("utf-8;") else { return }
        removexattr(file.path, attribute, 0)
    }
}
