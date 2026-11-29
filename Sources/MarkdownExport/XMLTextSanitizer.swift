import Foundation
import MarkdownCore

/// Strips characters that are illegal in an XML 1.0 document even when escaped,
/// so emitted `document.xml` (DOCX) / XHTML (EPUB) stays well-formed.
///
/// XML 1.0's `Char` production forbids the C0 control characters except tab
/// (U+0009), line feed (U+000A), and carriage return (U+000D), and also the two
/// BMP noncharacters U+FFFE and U+FFFF; a numeric reference to any of these is
/// illegal too, so they cannot be escaped — only removed. A `.md` file authored
/// elsewhere can contain such a byte (e.g. a vertical tab, form feed, or a stray
/// U+FFFF from a mis-decoded file), and file loading does not run the paste-time
/// control-character stripping, so the export emit sites filter here.
/// (Supplementary-plane noncharacters like U+1FFFF are permitted by the `Char`
/// production's `[#x10000-#x10FFFF]` range and pass through.)
public enum XMLTextSanitizer {
    public static func removingXMLIllegalControls(_ string: String) -> String {
        guard string.unicodeScalars.contains(where: { !isLegalXMLScalar($0) }) else {
            return string
        }
        return String(String.UnicodeScalarView(string.unicodeScalars.filter(isLegalXMLScalar)))
    }

    static func isLegalXMLScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A, 0x0D:
            return true
        case 0x00...0x1F:
            return false
        case 0xFFFE, 0xFFFF:
            return false
        default:
            return true
        }
    }
}
