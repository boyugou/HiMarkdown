import Foundation
import MarkdownCore
import OSLog
import PlatformKit

extension MyFilesStore {
    private static let moveQueue = DispatchQueue(label: "com.boyugou.himarkdown.my-files-move")

    static func moveInBackground(
        _ items: [MyFilesItem], into destination: URL, outsideFolders: [URL]
    ) async throws -> [URL: URL] {
        try await withCheckedThrowingContinuation { continuation in
            moveQueue.async {
                continuation.resume(with: Result {
                    try MyFilesStore().move(items, into: destination, outsideFolders: outsideFolders)
                })
            }
        }
    }

    private struct Move {
        let item: MyFilesItem
        let destination: URL
    }

    private struct Rewrite {
        let destination: URL
        let originalSnapshot: URL
        let rewrittenSnapshot: URL
    }

    @discardableResult
    func move(_ item: MyFilesItem, into destination: URL) throws -> URL {
        try move([item], into: destination)[item.url] ?? item.url
    }

    /// Plans all names before inspecting references, then relocates the selected
    /// items together. Assets outside the selection keep their existing paths
    /// so notes left behind can keep referring to them. The links in a note that goes to
    /// another place, such as from an outside folder to My Files, stay as they are: no
    /// path leads from one place to the other.
    @discardableResult
    func move(
        _ items: [MyFilesItem], into destination: URL, outsideFolders: [URL] = []
    ) throws -> [URL: URL] {
        func place(of url: URL) -> URL? {
            (outsideFolders + [Self.documentsRoot]).first { url.path(inside: $0) != nil }
        }
        let target = place(of: destination)
        let targetFolder = destination.resolvingSymlinksInPath().standardizedFileURL
        let caseSensitive = try destination.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames ?? true
        func nameKey(_ url: URL) -> String {
            let name = url.lastPathComponent
            return caseSensitive ? name : name.folding(options: .caseInsensitive, locale: nil)
        }

        func pathKey(_ path: String) -> String {
            caseSensitive ? path : path.folding(options: .caseInsensitive, locale: nil)
        }

        var reserved: Set<String> = []
        var seen: Set<String> = []
        var moves: [Move] = []
        for item in items {
            let source = item.url.resolvingSymlinksInPath().standardizedFileURL
            guard pathKey(source.deletingLastPathComponent().path) != pathKey(targetFolder.path),
                  seen.insert(pathKey(source.path)).inserted else { continue }
            if item.isDirectory,
               targetFolder.pathComponents.map(pathKey).starts(with: source.pathComponents.map(pathKey)) {
                throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSURLErrorKey: destination])
            }
            let base = item.isDirectory
                ? item.url.lastPathComponent
                : item.url.deletingPathExtension().lastPathComponent
            let ext = item.isDirectory ? nil : item.url.pathExtension
            let target = uniqueURL(forBaseName: base, extension: ext, in: destination) {
                reserved.contains(nameKey($0))
            }
            reserved.insert(nameKey(target))
            moves.append(Move(item: item, destination: target))
        }
        guard !moves.isEmpty else { return [:] }

        // Keep snapshots on disk so a folder full of large notes never holds
        // two in-memory copies of every document during the transaction.
        let staging = fileManager.temporaryDirectory.appendingPathComponent(
            "MyFilesMove-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: staging) }
        let rewrites = try referenceRewrites(
            for: moves.filter { place(of: $0.item.url) == target }, caseSensitive: caseSensitive, staging: staging
        )
        var moved: [Move] = []
        var rewritten: [Rewrite] = []
        do {
            for move in moves {
                try relocate(move.item.url, to: move.destination)
                moved.append(move)
            }
            for rewrite in rewrites {
                // A concurrent edit during move preparation must win over our
                // rewritten snapshot. Abort the batch and try to restore the
                // original paths if the bytes no longer match.
                guard try Data(contentsOf: rewrite.destination) == Data(contentsOf: rewrite.originalSnapshot) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: rewrite.destination])
                }
                try Data(contentsOf: rewrite.rewrittenSnapshot).replaceContents(ofFileAt: rewrite.destination)
                rewritten.append(rewrite)
            }
        } catch {
            let log = Logger(subsystem: "com.boyugou.himarkdown", category: "MyFilesMove")
            for rewrite in rewritten.reversed() {
                do {
                    let current = try Data(contentsOf: rewrite.destination)
                    guard current == (try Data(contentsOf: rewrite.rewrittenSnapshot)) else { continue }
                    try Data(contentsOf: rewrite.originalSnapshot).replaceContents(ofFileAt: rewrite.destination)
                } catch {
                    log
                        .error(
                            "Could not restore Markdown during move rollback: \(error.localizedDescription, privacy: .private)"
                        )
                }
            }
            for move in moved.reversed() {
                do { try relocate(move.destination, to: move.item.url) }
                catch {
                    log
                        .error(
                            "Could not restore file location during move rollback: \(error.localizedDescription, privacy: .private)"
                        )
                }
            }
            throw error
        }
        return Dictionary(uniqueKeysWithValues: moved.map { ($0.item.url, $0.destination) })
    }

    private func referenceRewrites(for moves: [Move], caseSensitive: Bool, staging: URL) throws -> [Rewrite] {
        // Direct targets are indexed once. The folder pass maps any descendant,
        // including non-Markdown attachments, without indexing the filesystem.
        func pathKey(_ path: String) -> String {
            caseSensitive ? path : path.folding(options: .caseInsensitive, locale: nil)
        }
        let destinations = Dictionary(uniqueKeysWithValues: moves.map {
            (pathKey($0.item.url.standardizedFileURL.path), $0.destination)
        })
        let folders = moves.filter(\.item.isDirectory)
        func relocatedTarget(_ url: URL) -> URL? {
            if let exact = destinations[pathKey(url.path)] { return exact }
            for folder in folders {
                let source = folder.item.url.standardizedFileURL.pathComponents
                let parts = url.pathComponents
                guard parts.map(pathKey).starts(with: source.map(pathKey)) else { continue }
                return parts.dropFirst(source.count).reduce(folder.destination) { $0.appendingPathComponent($1) }
            }
            return nil
        }

        var rewrites: [Rewrite] = []
        for move in moves {
            for original in try markdownDocuments(in: move.item) {
                guard let destination = relocatedTarget(original.standardizedFileURL) else { continue }
                let bytes = try Data(contentsOf: original)
                guard let decoded = MarkdownFileEncoding.decode(bytes) else { continue }
                let source = MarkdownRelativeReferenceRebaser.rebase(
                    decoded.text, from: original, to: destination, relocatedTarget: relocatedTarget,
                    isMissing: Self.isMissing
                )
                guard !source.utf8.elementsEqual(decoded.text.utf8) else { continue }
                guard let body = source.data(using: decoded.encoding.encoding) else {
                    throw CocoaError(.fileWriteInapplicableStringEncoding, userInfo: [NSURLErrorKey: original])
                }
                let originalSnapshot = staging.appendingPathComponent("\(rewrites.count)-original")
                let rewrittenSnapshot = staging.appendingPathComponent("\(rewrites.count)-updated")
                try bytes.write(to: originalSnapshot)
                try (Data(decoded.encoding.bom) + body).write(to: rewrittenSnapshot)
                rewrites.append(Rewrite(
                    destination: destination,
                    originalSnapshot: originalSnapshot,
                    rewrittenSnapshot: rewrittenSnapshot
                ))
            }
        }
        return rewrites
    }

    /// iCloud Drive can keep `.map.png.icloud` in the place of a file that is not on
    /// the device.
    private static func isMissing(_ file: URL) -> Bool {
        let placeholder = file.deletingLastPathComponent()
            .appendingPathComponent(".\(file.lastPathComponent).icloud")
        return file.isMissingFile && placeholder.isMissingFile
    }

    private func markdownDocuments(in item: MyFilesItem) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey]
        let values = try item.url.resourceValues(forKeys: keys)
        guard values.isSymbolicLink != true else { return [] }
        if !item.isDirectory { return values.isRegularFile == true ? [item.url] : [] }
        var listingError: Error?
        guard let contents = fileManager.enumerator(
            at: item.url, includingPropertiesForKeys: Array(keys), options: [],
            errorHandler: { _, error in
                listingError = error
                return false
            }
        ) else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: item.url])
        }
        var documents: [URL] = []
        for case let url as URL in contents {
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                contents.skipDescendants()
            } else if values.isRegularFile == true, MarkdownFileTypes.isDocument(url) {
                documents.append(url)
            }
        }
        if let listingError { throw listingError }
        return documents
    }
}
