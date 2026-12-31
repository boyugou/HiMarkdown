import Foundation
import MarkdownCore
import OSLog
import PlatformKit

extension MyFilesStore {
    private static let moveQueue = DispatchQueue(label: "com.boyugou.himarkdown.my-files-move")

    struct Moved {
        /// The new places by the old ones.
        var places: [URL: URL] = [:]
        /// Notes that are only in the cloud, at their new places. Their own links may lead to the
        /// wrong place now.
        var unread: [URL] = []
    }

    /// Gives notes that are only in the cloud a short time to arrive before they move, because a
    /// relative link in them needs a change.
    static func getFromCloud(_ items: [MyFilesItem], into destination: URL, outsideFolders: [URL]) async {
        await Task.detached(priority: .userInitiated) {
            let store = MyFilesStore(), target = place(of: destination, outsideFolders: outsideFolders)
            var coming = items.filter { place(of: $0.url, outsideFolders: outsideFolders) == target }
                .flatMap { (try? store.markdownDocuments(in: $0)) ?? [] }
                .filter { store.isOnlyInCloud($0) }
                .filter { (try? FileManager.default.startDownloadingUbiquitousItem(at: $0)) != nil }
            let end = ContinuousClock.now + .seconds(5)
            while !coming.isEmpty, ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(100))
                coming.removeAll { !store.isOnlyInCloud($0) }
            }
        }.value
    }

    /// The added folder, or My Files, that has this file.
    private static func place(of url: URL, outsideFolders: [URL]) -> URL? {
        (outsideFolders + [documentsRoot]).first { url.path(inside: $0) != nil }
    }

    static func moveInBackground(
        _ items: [MyFilesItem], into destination: URL, outsideFolders: [URL]
    ) async throws -> Moved {
        try await withCheckedThrowingContinuation { continuation in
            moveQueue.async {
                continuation.resume(with: Result {
                    try MyFilesStore().move(items, into: destination, outsideFolders: outsideFolders)
                })
            }
        }
    }

    struct Move {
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
        try move([item], into: destination).places[item.url] ?? item.url
    }

    /// Plans all names before inspecting references, then relocates the selected
    /// items together. Assets outside the selection keep their existing paths
    /// so notes left behind can keep referring to them. The links in a note that goes to
    /// another place, such as from an outside folder to My Files, stay as they are: no
    /// path leads from one place to the other.
    @discardableResult
    func move(
        _ items: [MyFilesItem], into destination: URL, outsideFolders: [URL] = []
    ) throws -> Moved {
        let target = Self.place(of: destination, outsideFolders: outsideFolders)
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
        guard !moves.isEmpty else { return Moved() }
        let followers = moves.filter { Self.place(of: $0.item.url, outsideFolders: outsideFolders) == target }
        let unread = try relocateWithLinks(moves, rewriting: followers, caseSensitive: caseSensitive)
        return Moved(
            places: Dictionary(uniqueKeysWithValues: moves.map { ($0.item.url, $0.destination) }), unread: unread
        )
    }

    /// Moves all of them or none, with the relative links in them.
    func relocateWithLinks(_ moves: [Move]) throws {
        guard let folder = moves.first?.destination.deletingLastPathComponent() else { return }
        let values = try folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        try relocateWithLinks(
            moves, rewriting: moves, caseSensitive: values.volumeSupportsCaseSensitiveNames ?? true
        )
    }

    /// Returns the new places of notes that it could not read.
    @discardableResult
    private func relocateWithLinks(
        _ moves: [Move], rewriting followers: [Move], caseSensitive: Bool
    ) throws -> [URL] {
        // Keep snapshots on disk so a folder full of large notes never holds
        // two in-memory copies of every document during the transaction.
        let staging = fileManager.temporaryDirectory.appendingPathComponent(
            "MyFilesMove-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: staging) }
        let (rewrites, unread) = try referenceRewrites(
            for: followers, caseSensitive: caseSensitive, staging: staging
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
                guard try replace(
                    rewrite.originalSnapshot, with: rewrite.rewrittenSnapshot, at: rewrite.destination
                ) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: rewrite.destination])
                }
                rewritten.append(rewrite)
            }
        } catch {
            let log = Logger(subsystem: "com.boyugou.himarkdown", category: "MyFilesMove")
            for rewrite in rewritten.reversed() {
                do {
                    _ = try replace(rewrite.rewrittenSnapshot, with: rewrite.originalSnapshot, at: rewrite.destination)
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
        return unread
    }

    private func referenceRewrites(
        for moves: [Move], caseSensitive: Bool, staging: URL
    ) throws -> (rewrites: [Rewrite], unread: [URL]) {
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

        var rewrites: [Rewrite] = [], unread: [URL] = []
        for move in moves {
            for original in try markdownDocuments(in: move.item) {
                guard let destination = relocatedTarget(original.standardizedFileURL) else { continue }
                // Reading it would get it from there first, however long that takes.
                if isOnlyInCloud(original) { unread.append(destination); continue }
                let bytes = try Data(regularFileAt: original)
                guard let decoded = MarkdownFileEncoding.decode(bytes),
                      // Without this, no link leads out of the folder that moves.
                      !move.item.isDirectory || decoded.text.contains("..")
                      || decoded.text.range(of: "%2e", options: .caseInsensitive) != nil else { continue }
                let source = MarkdownRelativeReferenceRebaser.rebase(
                    decoded.text, from: original, to: destination, relocatedTarget: relocatedTarget,
                    isMissing: { Self.isMissing($0) && !FileMoves.isElsewhere($0, linkedIn: original) }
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
        return (rewrites, unread)
    }

    /// Returns false if the file has other contents than `old`. Nobody else writes between the look
    /// and the change.
    private func replace(_ old: URL, with new: URL, at place: URL) throws -> Bool {
        var isSame = false
        try coordinate(writing: place, options: []) { file in
            isSame = try Data(regularFileAt: file) == Data(regularFileAt: old)
            if isSame { try Data(regularFileAt: new).replaceContents(ofFileAt: file) }
        }
        return isSame
    }

    /// The text of a note after it has got another name in its folder, with its links to itself.
    static func text(_ text: String, ofNoteRenamedFrom old: URL, to new: URL) -> String {
        let values = try? new.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        let options: String.CompareOptions = values?.volumeSupportsCaseSensitiveNames == false ? .caseInsensitive : []
        return MarkdownRelativeReferenceRebaser.rebase(
            text, from: old, to: new, relocatedTarget: { target in
                // Nothing is at the old place any more, so only its folder can be compared.
                target.lastPathComponent.compare(old.lastPathComponent, options: options) == .orderedSame
                    && target.deletingLastPathComponent().isSameFile(as: old.deletingLastPathComponent()) ? new : nil
            }
        )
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
