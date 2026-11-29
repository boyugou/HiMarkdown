import Foundation
import MarkdownCore

public enum MarkdownPasteSanitizer {
    /// Removes invisible C0/C1 control characters from pasted text while
    /// preserving tab, line feed, and carriage return (line-ending
    /// normalization handles CR separately).
    ///
    /// Text copied from PDFs, terminals, and some web pages carries stray
    /// control bytes — NUL, form feed, escape, vertical tab, the C1 block —
    /// that are invisible in the editor but corrupt the on-disk source and can
    /// break downstream tools. Stripping them on paste keeps the document
    /// clean. Only the C0 (`0x00`–`0x1F`) and C1 (`0x80`–`0x9F`) control
    /// ranges plus DEL (`0x7F`) are removed; legitimate whitespace and format
    /// characters such as the zero-width joiner used in emoji/CJK sequences are
    /// left untouched, so paste never mangles valid content.
    public static func stripInvisibleControlCharacters(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        result.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x09, 0x0A, 0x0D:
                result.append(scalar) // tab, LF, CR are legitimate whitespace
            case 0x00...0x1F, 0x7F, 0x80...0x9F:
                continue // other C0/C1 controls and DEL are dropped
            default:
                result.append(scalar)
            }
        }
        return String(result)
    }
}
