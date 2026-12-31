import CryptoKit
import Foundation

/// Only manual decodes need a separate record. The file may keep its timestamp
/// across a replacement, and converting the decoded text back can change bytes.
struct ManualEncodingBaseline: Sendable, Equatable {
    private let digest: SHA256.Digest

    init(_ bytes: Data) {
        digest = SHA256.hash(data: bytes)
    }

    func matches(contentsOf url: URL) throws -> Bool {
        try self == ManualEncodingBaseline(Data(regularFileAt: url))
    }
}

/// Encodings the user can explicitly choose via "Reopen with Encoding" to
/// re-decode a file whose bytes are not UTF-8. Auto-detection of these is
/// deliberately not attempted — heuristic detection misidentifies legacy
/// encodings (e.g. any byte sequence is valid Latin-1), so the user names the
/// encoding instead. Decoding is pure over `Data`, so it is unit-testable.
enum ManualTextEncoding: String, CaseIterable, Identifiable {
    case utf8
    case utf16
    case windowsLatin1   // Windows-1252 (Western)
    case isoLatin1       // ISO 8859-1 (Western)
    case macRoman
    case gb18030         // Chinese (Simplified)
    case big5            // Chinese (Traditional)
    case shiftJIS        // Japanese
    case japaneseEUC     // Japanese
    case eucKR           // Korean

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .utf8: return "Unicode (UTF-8)"
        case .utf16: return "Unicode (UTF-16)"
        case .windowsLatin1: return "Western (Windows-1252)"
        case .isoLatin1: return "Western (ISO Latin 1)"
        case .macRoman: return "Western (Mac OS Roman)"
        case .gb18030: return "Chinese, Simplified (GB 18030)"
        case .big5: return "Chinese, Traditional (Big5)"
        case .shiftJIS: return "Japanese (Shift JIS)"
        case .japaneseEUC: return "Japanese (EUC)"
        case .eucKR: return "Korean (EUC-KR)"
        }
    }

    var stringEncoding: String.Encoding {
        switch self {
        case .utf8: return .utf8
        case .utf16: return .utf16
        case .windowsLatin1: return .windowsCP1252
        case .isoLatin1: return .isoLatin1
        case .macRoman: return .macOSRoman
        case .shiftJIS: return .shiftJIS
        case .japaneseEUC: return .japaneseEUC
        case .gb18030: return Self.cfEncoding(CFStringEncodings.GB_18030_2000)
        case .big5: return Self.cfEncoding(CFStringEncodings.big5)
        case .eucKR: return Self.cfEncoding(CFStringEncodings.EUC_KR)
        }
    }

    /// Decodes `data` with this encoding, or `nil` when the bytes are not valid
    /// in it.
    func decode(_ data: Data) -> String? {
        String(data: data, encoding: stringEncoding)
    }

    private static func cfEncoding(_ encoding: CFStringEncodings) -> String.Encoding {
        let raw = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
        return String.Encoding(rawValue: raw)
    }
}
