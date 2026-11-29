import Foundation

/// Builds a ZIP archive with every entry STORED (uncompressed).
///
/// `.docx` (Office Open XML) and `.epub` are both ZIP packages; STORED entries
/// keep the writer dependency-free (no deflate) and are accepted by Word, Pages,
/// and EPUB readers. Entries are emitted in insertion order, so a caller can
/// place EPUB's required-first `mimetype` entry before anything else.
///
/// The archive is a flat list of files keyed by forward-slash paths (no leading
/// slash, e.g. `word/document.xml`). This is a writer only — there is no read
/// side.
public struct StoredZipArchive {
    private struct Entry {
        let path: String
        let byteCount: Int
        let crc: UInt32
        let localHeaderOffset: Int
    }

    private var fileSection = Data()
    private var entries: [Entry] = []

    public init() {}

    /// Appends a file at `path` with the given bytes.
    public mutating func addFile(path: String, data: Data) {
        let crc = Self.crc32(data)
        let offset = fileSection.count
        let nameBytes = Array(path.utf8)

        var header = Data()
        header.appendUInt32LE(0x04034b50)            // local file header signature
        header.appendUInt16LE(20)                    // version needed to extract
        header.appendUInt16LE(0)                     // general-purpose flags
        header.appendUInt16LE(0)                     // compression: 0 = stored
        header.appendUInt16LE(0)                     // last-mod time
        header.appendUInt16LE(0x21)                  // last-mod date (1980-01-01)
        header.appendUInt32LE(crc)
        header.appendUInt32LE(UInt32(data.count))    // compressed size (== stored)
        header.appendUInt32LE(UInt32(data.count))    // uncompressed size
        header.appendUInt16LE(UInt16(nameBytes.count))
        header.appendUInt16LE(0)                     // extra field length
        header.append(contentsOf: nameBytes)

        fileSection.append(header)
        fileSection.append(data)
        entries.append(Entry(path: path, byteCount: data.count, crc: crc, localHeaderOffset: offset))
    }

    public mutating func addFile(path: String, string: String) {
        addFile(path: path, data: Data(string.utf8))
    }

    /// The complete archive: the file section (local headers + data) followed by
    /// the central directory and the end-of-central-directory record.
    public func archiveData() -> Data {
        var result = fileSection
        let centralDirectoryOffset = result.count

        for entry in entries {
            let nameBytes = Array(entry.path.utf8)
            var record = Data()
            record.appendUInt32LE(0x02014b50)        // central directory header signature
            record.appendUInt16LE(20)                // version made by
            record.appendUInt16LE(20)                // version needed to extract
            record.appendUInt16LE(0)                 // general-purpose flags
            record.appendUInt16LE(0)                 // compression: stored
            record.appendUInt16LE(0)                 // last-mod time
            record.appendUInt16LE(0x21)              // last-mod date
            record.appendUInt32LE(entry.crc)
            record.appendUInt32LE(UInt32(entry.byteCount))   // compressed size
            record.appendUInt32LE(UInt32(entry.byteCount))   // uncompressed size
            record.appendUInt16LE(UInt16(nameBytes.count))
            record.appendUInt16LE(0)                 // extra field length
            record.appendUInt16LE(0)                 // file comment length
            record.appendUInt16LE(0)                 // disk number start
            record.appendUInt16LE(0)                 // internal file attributes
            record.appendUInt32LE(0)                 // external file attributes
            record.appendUInt32LE(UInt32(entry.localHeaderOffset))
            record.append(contentsOf: nameBytes)
            result.append(record)
        }

        let centralDirectorySize = result.count - centralDirectoryOffset
        var eocd = Data()
        eocd.appendUInt32LE(0x06054b50)              // end-of-central-directory signature
        eocd.appendUInt16LE(0)                       // number of this disk
        eocd.appendUInt16LE(0)                       // disk where central directory starts
        eocd.appendUInt16LE(UInt16(entries.count))   // central directory records on this disk
        eocd.appendUInt16LE(UInt16(entries.count))   // total central directory records
        eocd.appendUInt32LE(UInt32(centralDirectorySize))
        eocd.appendUInt32LE(UInt32(centralDirectoryOffset))
        eocd.appendUInt16LE(0)                       // comment length
        result.append(eocd)
        return result
    }

    // MARK: - CRC32 (IEEE, reflected, polynomial 0xEDB88320)

    private static let crcTable: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
