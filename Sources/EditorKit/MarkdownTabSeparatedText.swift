import Foundation

/// The plain-text clipboard representation used by spreadsheets. A quoted field
/// may contain tabs and physical line endings; a doubled quote is one literal quote.
enum MarkdownTabSeparatedText {
    static func rows(in text: String, explicitFormat: Bool) -> [[String]]? {
        var source = text
        return source.withUTF8 { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty,
                  explicitFormat || memchr(base, 9, bytes.count) != nil else { return nil }
            var reader = Reader(bytes: bytes)
            var rows: [[String]] = []
            var row: [String] = []
            while true {
                guard let field = reader.field() else { return nil }
                row.append(field)
                if reader.offset < bytes.count, bytes[reader.offset] == 9 {
                    reader.offset += 1
                    continue
                }
                // Untyped prose with a single tabbed line and tab-indented code
                // are both common. Require a column boundary on every record.
                guard explicitFormat || row.count > 1 else { return nil }
                rows.append(row)
                if reader.offset < bytes.count {
                    if bytes[reader.offset] == 13 { reader.offset += 1 }
                    if reader.offset < bytes.count, bytes[reader.offset] == 10 { reader.offset += 1 }
                }
                guard reader.offset < bytes.count else { break }
                row = []
            }
            if explicitFormat { return rows.count > 1 || rows[0].count > 1 ? rows : nil }
            guard rows.count >= 2, rows.contains(where: { $0.first?.isEmpty == false }) else { return nil }
            return rows
        }
    }

    static func escapedField(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == 9 || $0 == 10 || $0 == 13 || $0 == 34 }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private struct Reader {
        let bytes: UnsafeBufferPointer<UInt8>
        var offset = 0

        mutating func field() -> String? {
            if offset == bytes.count || bytes[offset] != 34 {
                let start = offset
                while offset < bytes.count, !isDelimiter(bytes[offset]) { offset += 1 }
                return String(decoding: bytes[start..<offset], as: UTF8.self)
            }
            offset += 1
            var start = offset
            var value = ""
            while offset < bytes.count {
                guard bytes[offset] == 34 else { offset += 1; continue }
                value += String(decoding: bytes[start..<offset], as: UTF8.self)
                offset += 1
                if offset == bytes.count || isDelimiter(bytes[offset]) { return value }
                guard bytes[offset] == 34 else { return nil }
                value.append("\"")
                offset += 1
                start = offset
            }
            return nil
        }

        private func isDelimiter(_ byte: UInt8) -> Bool { byte == 9 || byte == 10 || byte == 13 }
    }
}
