import Foundation
import PlatformKit
import MarkdownCore

public final class MarkdownImageCache {
    /// A file's identity and version. A different inode (atomic replace), size,
    /// or modification time (nanosecond resolution) means a decoded image is stale.
    private struct FileSignature: Equatable {
        let inode: UInt64
        let size: Int64
        let modifiedNanoseconds: Int64
    }

    private struct Entry {
        let image: PlatformImage
        let signature: FileSignature
        let pixelCost: Int
        var lastAccess: UInt64
    }

    private var entries: [URL: Entry] = [:]
    /// Decoded `data:` URL images keyed by the full data-URL string. Decoding
    /// base64 + building an PlatformImage on every render pass would re-do work for
    /// a string that never changes; this memoizes it. Capped to a small count
    /// since embedded images are rare and each can be large.
    private var dataURLEntries: [String: PlatformImage] = [:]
    private let maxDataURLEntries = 16
    private var dataURLOrder: [String] = []
    private let maxPixelCost: Int
    private var accessCounter: UInt64 = 0
    private(set) var currentPixelCost = 0

    public init(maxPixelCost: Int = 48_000_000) {
        self.maxPixelCost = max(1, maxPixelCost)
    }

    /// The decoded image for `url`. Every hit re-reads the file's `stat`
    /// signature (about a microsecond), so a rewrite is visible on the very
    /// next call; an asynchronous change event cannot give that guarantee.
    public func image(at url: URL) -> PlatformImage? {
        let standardizedURL = url.standardizedFileURL
        let signature = fileSignature(for: standardizedURL)

        if let entry = entries[standardizedURL], let signature, entry.signature == signature {
            accessCounter += 1
            entries[standardizedURL]?.lastAccess = accessCounter
            return entry.image
        }

        removeEntry(for: standardizedURL)

        guard let signature,
              let image = PlatformImage(contentsOf: standardizedURL),
              image.size.width > 0,
              image.size.height > 0 else {
            return nil
        }

        accessCounter += 1
        let pixelCost = imagePixelCost(image)
        entries[standardizedURL] = Entry(
            image: image,
            signature: signature,
            pixelCost: pixelCost,
            lastAccess: accessCounter
        )
        currentPixelCost += pixelCost
        evictIfNeeded(keeping: standardizedURL)
        return image
    }

    /// Decodes (and memoizes) an image from a `data:` URL of the form
    /// `data:[<mediatype>][;base64],<payload>`. Only base64 payloads are
    /// supported (percent-encoded text payloads are not images). Returns nil
    /// for malformed URLs or undecodable image data.
    public func dataURLImage(_ dataURL: String) -> PlatformImage? {
        if let cached = dataURLEntries[dataURL] {
            return cached
        }
        guard let commaIndex = dataURL.firstIndex(of: ",") else { return nil }
        let header = dataURL[dataURL.startIndex..<commaIndex]
        guard header.contains("base64") else { return nil }
        let payload = String(dataURL[dataURL.index(after: commaIndex)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]),
              let image = PlatformImage(data: data),
              image.size.width > 0, image.size.height > 0 else {
            return nil
        }
        dataURLEntries[dataURL] = image
        dataURLOrder.append(dataURL)
        if dataURLOrder.count > maxDataURLEntries {
            let evicted = dataURLOrder.removeFirst()
            dataURLEntries.removeValue(forKey: evicted)
        }
        return image
    }

    public func removeAll() {
        entries.removeAll()
        currentPixelCost = 0
        // Also release the decoded data-URL images; a clear is meant to free
        // memory, and these are otherwise retained until evicted.
        dataURLEntries.removeAll()
        dataURLOrder.removeAll()
    }

    /// `nil` when the file cannot be `stat`ed (missing, unreadable): never fresh.
    private func fileSignature(for url: URL) -> FileSignature? {
        url.withUnsafeFileSystemRepresentation { path -> FileSignature? in
            guard let path else { return nil }
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }
            return FileSignature(
                inode: UInt64(info.st_ino),
                size: Int64(info.st_size),
                modifiedNanoseconds: Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
            )
        }
    }

    private func removeEntry(for url: URL) {
        guard let entry = entries.removeValue(forKey: url) else {
            return
        }
        currentPixelCost = max(0, currentPixelCost - entry.pixelCost)
    }

    private func evictIfNeeded(keeping protectedURL: URL) {
        while currentPixelCost > maxPixelCost, entries.count > 1 {
            guard let evictionURL = entries
                .filter({ $0.key != protectedURL })
                .min(by: { $0.value.lastAccess < $1.value.lastAccess })?
                .key else {
                return
            }

            removeEntry(for: evictionURL)
        }
    }

    private func imagePixelCost(_ image: PlatformImage) -> Int {
        let pixelSize = image.pixelDimensions
        return max(1, Int(pixelSize.width * pixelSize.height))
    }
}
