import Darwin
import Foundation
import MarkdownExport

/// All foreground scenes consume the same inbox. Payload I/O stays off the main
/// actor, and a share can be acknowledged by only one drain at a time.
actor ShareInboxImporter {
    static let shared = ShareInboxImporter()

    func importPendingIntoMyFiles() -> [URL] {
        guard let inbox = ShareInboxContainer.inboxDirectory() else { return [] }
        return importPending(from: inbox, into: MyFilesStore.documentsRoot)
    }

    func importPending(from inbox: URL, into root: URL) -> [URL] {
        var arrived: [URL] = []
        for (directory, manifest) in ShareInboxDrain.pendingItems(in: inbox) {
            let output = ShareInboxOutput(directory: directory, root: root)
            do {
                let document = try output.write(manifest)
                let completed = inbox.appendingPathComponent(".imported-\(directory.lastPathComponent)")
                try FileManager.default.moveItem(at: directory, to: completed)
                try? FileManager.default.removeItem(at: completed)
                if FileManager.default.fileExists(atPath: document.path) { arrived.append(document) }
            } catch {
                // The extension already acknowledged this share. Keep the input
                // and its publication receipts for the next foreground pass.
                continue
            }
        }
        return arrived
    }
}

/// A receipt names the destination before an exclusive, same-volume rename
/// consumes its hidden prepared file. On restart that missing prepared file
/// identifies an already published output, even if the user has edited it.
struct ShareInboxOutput {
    let directory: URL
    let root: URL

    func write(_ manifest: ShareInboxManifest) throws -> URL {
        // A user can move or delete the finished note before the inbox is
        // acknowledged. Its prepared file was consumed, so honor that action.
        if let document = try recordedDestination("note"), try exists(root), try !exists(preparedFile("note")) {
            return document
        }
        let title = manifest.suggestedTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let supplied = title.flatMap { $0.isEmpty ? nil : $0 }
        let data: Data
        let suggested: String?
        switch manifest.kind {
        case .text, .markdownFile:
            data = try Data(contentsOf: payloadURL(manifest), options: .mappedIfSafe)
            guard let decoded = MarkdownFileEncoding.decode(data) else { throw CocoaError(.fileReadCorruptFile) }
            suggested = supplied ?? MarkdownDocumentTitleHeuristic.suggestedTitle(from: decoded.text)
        case .image:
            let payload = try payloadURL(manifest)
            let base = "image-\(directory.lastPathComponent.lowercased())"
            let asset = try publish("image", base: base, ext: payload.pathExtension) { prepared in
                try Data(contentsOf: payload, options: .mappedIfSafe).write(to: prepared, options: .atomic)
            }
            let reference = asset.lastPathComponent.replacingOccurrences(of: " ", with: "%20")
            data = Data("![](\(reference))\n".utf8)
            suggested = supplied
        case .url:
            guard let string = manifest.urlString,
                  let url = URL(string: string) else { throw CocoaError(.fileReadCorruptFile) }
            let title = manifest.linkTitle ?? supplied ?? ShareDraft.url(string, title: nil).suggestedBaseName
            let label = title.split(whereSeparator: \.isNewline).joined(separator: " ")
                .replacingOccurrences(of: #"\"#, with: #"\\"#)
                .replacingOccurrences(of: "[", with: #"\["#)
                .replacingOccurrences(of: "]", with: #"\]"#)
            let raw = url.absoluteString
            let destination = raw.contains("(") || raw.contains(")") ? "<\(raw)>" : raw
            data = Data("[\(label)](\(destination))\n".utf8)
            suggested = supplied ?? title
        }
        let safe = ShareDraft.sanitizeFileNameComponent(suggested ?? "")
        let base = safe.isEmpty ? defaultName(for: manifest.createdAt) : safe
        return try publish("note", base: base, ext: "md") { prepared in
            try data.write(to: prepared, options: .atomic)
        }
    }

    private func defaultName(for date: Date) -> String {
        let stamp = DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
        return ShareDraft.sanitizeFileNameComponent(NSLocalizedString("Shared", comment: "") + " " + stamp)
    }

    private func payloadURL(_ manifest: ShareInboxManifest) throws -> URL {
        guard let name = manifest.payloadFileName, name == "payload" || name.hasPrefix("payload."),
              name == (name as NSString).lastPathComponent else { throw CocoaError(.fileReadCorruptFile) }
        return directory.appendingPathComponent(name)
    }

    private func preparedFile(_ role: String) -> URL {
        root.appendingPathComponent(".himarkdown-share-\(directory.lastPathComponent)-\(role)")
    }

    private func receiptFile(_ role: String) -> URL {
        directory.appendingPathComponent("\(role)-destination.json")
    }

    private func recordedDestination(_ role: String) throws -> URL? {
        let receipt = receiptFile(role)
        guard try exists(receipt) else { return nil }
        let name = try JSONDecoder().decode(String.self, from: Data(contentsOf: receipt))
        guard !name.isEmpty, !name.hasPrefix("."), name == (name as NSString).lastPathComponent else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return root.appendingPathComponent(name)
    }

    private func publish(_ role: String, base: String, ext: String, prepare: (URL) throws -> Void) throws -> URL {
        let prepared = preparedFile(role)
        if let target = try recordedDestination(role) {
            if try exists(prepared) {
                if try moveExclusively(prepared, to: target) { return target }
            } else if try exists(target) {
                return target
            } else {
                try prepare(prepared)
            }
        } else {
            try prepare(prepared)
        }

        var ordinal = 1
        while true {
            let suffix = ordinal == 1 ? "" : " \(ordinal)"
            let name = base + suffix + (ext.isEmpty ? "" : ".\(ext)")
            let target = root.appendingPathComponent(name)
            if try !exists(target) {
                try JSONEncoder().encode(name).write(to: receiptFile(role), options: .atomic)
                if try moveExclusively(prepared, to: target) { return target }
            }
            ordinal += 1
        }
    }

    // Only ENOENT means absent. A protected file or inaccessible directory must
    // keep the share pending. lstat also counts dangling links as occupied names.
    private func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        let code = errno
        if code == ENOENT { return false }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }

    private func moveExclusively(_ prepared: URL, to target: URL) throws -> Bool {
        if renamex_np(prepared.path, target.path, UInt32(RENAME_EXCL)) == 0 { return true }
        let code = errno
        if code == EEXIST { return false }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }
}
