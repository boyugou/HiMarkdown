import Foundation

/// Content types staged by the extension and published into My Files.
enum ShareInboxItemKind: String, Codable {
    case text
    case markdownFile
    case url
    case image
}

/// One captured share, staged as `<root>/<uuid>/manifest.json` plus an
/// optional payload file. `.url` items carry no payload file — the URL lives
/// directly in `urlString`, since a bare string round-trips through JSON
/// more simply than a second on-disk file would.
struct ShareInboxManifest: Codable {
    let kind: ShareInboxItemKind
    let createdAt: Date
    /// The document name the share sheet resolved: seeded from the payload's own
    /// title (a shared URL's page title, an image's suggested name, or the text's
    /// first heading) and possibly edited by the user before saving. The drain
    /// treats it as the authoritative base name; `nil` falls back to a
    /// kind-appropriate default at drain time.
    let suggestedTitle: String?
    /// The sharing app's display name, used only for future UX (e.g. "via
    /// Safari") — never surfaced in document content or copy per the brand
    /// guard (only "Hi Markdown" / "My Files" may appear there).
    let sourceApp: String?
    /// File name of the payload inside this item's own directory (relative,
    /// not a full path). `nil` for `.url` items.
    let payloadFileName: String?
    let urlString: String?
    let linkTitle: String?
}

/// Writes one shared item into the inbox. The payload lands first and the
/// manifest last, so a directory scan never observes a half-written item —
/// manifest presence is the completeness signal `ShareInboxDrain` trusts —
/// and two near-simultaneous shares can never collide (each gets its own
/// UUID directory).
enum ShareInboxWriter {
    @discardableResult
    static func write(
        kind: ShareInboxItemKind,
        payload: Data?,
        payloadFileExtension: String?,
        urlString: String?,
        linkTitle: String? = nil,
        suggestedTitle: String?,
        sourceApp: String?,
        createdAt: Date,
        into root: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        let itemDirectory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: itemDirectory, withIntermediateDirectories: true)
        var complete = false
        defer { if !complete { try? fileManager.removeItem(at: itemDirectory) } }

        var payloadFileName: String?
        if let payload {
            let name = "payload" + (payloadFileExtension.map { ".\($0)" } ?? "")
            try payload.write(to: itemDirectory.appendingPathComponent(name), options: .atomic)
            payloadFileName = name
        }

        let manifest = ShareInboxManifest(
            kind: kind,
            createdAt: createdAt,
            suggestedTitle: suggestedTitle,
            sourceApp: sourceApp,
            payloadFileName: payloadFileName,
            urlString: urlString,
            linkTitle: linkTitle
        )
        let manifestData = try JSONEncoder().encode(manifest)
        try manifestData.write(to: itemDirectory.appendingPathComponent("manifest.json"), options: .atomic)
        complete = true
        return itemDirectory
    }
}

enum ShareInboxDrain {
    /// Every COMPLETE item (manifest present) under `root`, oldest first. A
    /// payload-only directory — an extension write still in progress, or one
    /// interrupted mid-write — has no manifest yet and is skipped; it becomes
    /// visible on a later drain once its manifest lands.
    static func pendingItems(
        in root: URL, fileManager: FileManager = .default
    ) -> [(directory: URL, manifest: ShareInboxManifest)] {
        guard let entries = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return []
        }
        let decoder = JSONDecoder()
        var items: [(directory: URL, manifest: ShareInboxManifest)] = []
        for directory in entries {
            // A committed directory was atomically moved aside before cleanup.
            let name = directory.lastPathComponent
            if name.hasPrefix(".imported-"), UUID(uuidString: String(name.dropFirst(10))) != nil {
                try? fileManager.removeItem(at: directory)
                continue
            }
            guard UUID(uuidString: name) != nil else { continue }
            let manifestURL = directory.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? decoder.decode(ShareInboxManifest.self, from: data) else { continue }
            items.append((directory, manifest))
        }
        return items.sorted { $0.manifest.createdAt < $1.manifest.createdAt }
    }
}
