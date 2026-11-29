import Foundation

/// The cross-device Handoff payload for an open document: its display name and
/// its verbatim Markdown source. The document lives in one device's local store
/// (the app opens files in place rather than holding a shared cloud container),
/// so a file path is not portable across devices — the CONTENT travels instead,
/// streamed over an `NSUserActivity` continuation stream. The receiving device
/// writes it into its own store and opens it, so an iPad and a Mac (or two
/// iPads) can hand a document back and forth regardless of where it lives.
public struct MarkdownHandoffPayload: Equatable, Sendable {
    /// The activity type both platforms advertise and continue. Platform-neutral
    /// (no `ios`/`mac` segment) so an iPad and a Mac recognise each other's
    /// activity. Declared in each app's `NSUserActivityTypes`.
    public static let activityType = "com.himarkdown.editing"

    /// `userInfo` key carrying the document name, so the receiver can show a
    /// sensible title before the stream completes.
    public static let fileNameKey = "fileName"

    /// `userInfo` key carrying the document's absolute file URL, used only as a
    /// fast path when the same file already resolves on the receiving device.
    public static let fileURLKey = "fileURL"

    public let fileName: String
    public let contents: String

    public init(fileName: String, contents: String) {
        self.fileName = fileName
        self.contents = contents
    }

    /// A length-prefixed binary frame written to the continuation stream:
    /// `[UInt32 big-endian name byte count][name UTF-8][contents UTF-8]`. Binary
    /// (not JSON) so a large document isn't bloated by string escaping.
    public func encoded() -> Data {
        let nameBytes = Array(fileName.utf8)
        var data = Data()
        let count = UInt32(nameBytes.count)
        data.append(UInt8((count >> 24) & 0xFF))
        data.append(UInt8((count >> 16) & 0xFF))
        data.append(UInt8((count >> 8) & 0xFF))
        data.append(UInt8(count & 0xFF))
        data.append(contentsOf: nameBytes)
        data.append(contentsOf: Array(contents.utf8))
        return data
    }

    /// Decodes a frame produced by `encoded()`. Returns nil for a short or
    /// malformed buffer (e.g. a truncated stream) so the caller can stay put
    /// rather than open a garbled document.
    public static func decode(_ data: Data) -> MarkdownHandoffPayload? {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return nil }
        let count = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
        let nameEnd = 4 + Int(count)
        guard nameEnd <= bytes.count else { return nil }
        guard let name = String(bytes: bytes[4..<nameEnd], encoding: .utf8),
              let contents = String(bytes: bytes[nameEnd...], encoding: .utf8) else { return nil }
        return MarkdownHandoffPayload(fileName: name, contents: contents)
    }
}
