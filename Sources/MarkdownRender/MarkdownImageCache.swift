import Foundation
import MarkdownCore
import PlatformKit

public enum MarkdownLocalImageLoadResult: Sendable {
    case image(PlatformImage)
    case permissionDenied
    case notFound
    /// The file is there, but no picture can be made of it.
    case notAPicture
    /// The host is still reading the file.
    case loading
}

public final class MarkdownImageCache {
    /// A file's identity and version. A different inode (atomic replace), size,
    /// or modification time (nanosecond resolution) means a decoded image is stale.
    public struct FileSignature: Equatable, Sendable {
        let inode: UInt64
        let size: Int64
        let modifiedNanoseconds: Int64
    }

    public enum FileRead: Sendable {
        case unchanged
        case resolved(MarkdownLocalImageLoadResult, signature: FileSignature?)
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
        if case let .image(image) = load(at: url) { return image }
        return nil
    }

    public func load(at url: URL) -> MarkdownLocalImageLoadResult {
        let standardizedURL = url.standardizedFileURL
        switch Self.readFile(at: standardizedURL, previousSignature: entries[standardizedURL]?.signature) {
        case .unchanged:
            guard let entry = entries[standardizedURL] else { return .notFound }
            accessCounter += 1
            entries[standardizedURL]?.lastAccess = accessCounter
            return .image(entry.image)
        case .resolved(let result, let signature):
            removeEntry(for: standardizedURL)
            if case .image(let image) = result, let signature {
                accessCounter += 1
                let pixelCost = imagePixelCost(image)
                entries[standardizedURL] = Entry(
                    image: image, signature: signature, pixelCost: pixelCost, lastAccess: accessCounter
                )
                currentPixelCost += pixelCost
                evictIfNeeded(keeping: standardizedURL)
            }
            return result
        }
    }

    /// Inspects the file and reads its bytes while the caller holds access.
    /// Existing images stay with their caller. Only a new image crosses to
    /// the editor when this runs on its background reader.
    public static func readFile(at url: URL, previousSignature: FileSignature?) -> FileRead {
        do {
            let signature = try fileSignature(for: url)
            guard signature != previousSignature else { return .unchanged }
            let bytes = try Data(regularFileAt: url)
            guard let image = PlatformImage(data: bytes), image.size.width > 0, image.size.height > 0 else {
                return .resolved(.notAPicture, signature: signature)
            }
            return .resolved(.image(image), signature: signature)
        } catch {
            if isPermissionError(error as NSError) { return .resolved(.permissionDenied, signature: nil) }
            let isNoFile = (error as? CocoaError)?.code == .fileReadUnsupportedScheme
            return .resolved(isNoFile ? .notAPicture : .notFound, signature: nil)
        }
    }

    private static func isPermissionError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoPermissionError { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(EACCES) || error.code == Int(EPERM) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionError(underlying)
        }
        return false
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

    public func removeFileImages() {
        entries.removeAll()
        currentPixelCost = 0
    }

    public func removeAll() {
        removeFileImages()
        // Also release the decoded data-URL images; a clear is meant to free
        // memory, and these are otherwise retained until evicted.
        dataURLEntries.removeAll()
        dataURLOrder.removeAll()
    }

    private static func fileSignature(for url: URL) throws -> FileSignature {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw CocoaError(.fileReadInvalidFileName) }
            var info = stat()
            guard stat(path, &info) == 0 else {
                let errorCode = errno
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode))
            }
            guard (info.st_mode & S_IFMT) == S_IFREG else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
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
