import CoreSpotlight
import Foundation
import PlatformKit
import UniformTypeIdentifiers

/// Indexes the local Markdown store into Core Spotlight so documents surface in
/// system search, and a tapped result reopens them. The item building and
/// excerpting are pure Foundation (unit-tested); the index calls wrap
/// `CSSearchableIndex`. The whole domain is rebuilt on launch and on foreground,
/// which keeps it simple and self-correcting after renames, moves, and deletes.
enum SpotlightIndexer {
    static let domainIdentifier = "com.himarkdown.documents"

    /// A searchable item for a document: its display name as the title and a
    /// short body excerpt as the description, keyed by file path so a Spotlight
    /// tap can reopen exactly that document.
    static func makeItem(for url: URL, contents: String) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: UTType.plainText)
        let title = url.deletingPathExtension().lastPathComponent
        attributes.title = title
        attributes.displayName = title
        attributes.contentDescription = excerpt(from: contents)
        return CSSearchableItem(
            uniqueIdentifier: url.path,
            domainIdentifier: domainIdentifier,
            attributeSet: attributes
        )
    }

    /// The first lines of body text, trimmed of leading heading markers and
    /// clipped, for the Spotlight subtitle.
    static func excerpt(from contents: String, limit: Int = 180) -> String {
        var text = ""
        for rawLine in contents.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let prose = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            text += (text.isEmpty ? "" : " ") + (prose.isEmpty ? line : prose)
            if text.count >= limit { break }
        }
        return text.count > limit ? String(text.prefix(limit)) + "\u{2026}" : text
    }

    /// Builds searchable items for every `.md` document under `root`.
    static func buildItems(root: URL, fileManager: FileManager = .default) -> [CSSearchableItem] {
        guard let enumerator = fileManager.enumerator(
            at: root, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var items: [CSSearchableItem] = []
        for case let url as URL in enumerator {
            guard MarkdownFileTypes.isDocument(url) else { continue }
            let contents = (try? Data(regularFileAt: url)).flatMap(MarkdownFileEncoding.decode)?.text ?? ""
            items.append(makeItem(for: url, contents: contents))
            if items.count >= 2000 { break }
        }
        return items
    }

    /// Rebuilds the document index off the main actor: clears this domain, then
    /// indexes the current documents.
    static func reindex(root: URL) {
        Task.detached(priority: .utility) {
            let items = buildItems(root: root)
            let index = CSSearchableIndex.default()
            index.deleteSearchableItems(withDomainIdentifiers: [domainIdentifier]) { _ in
                guard !items.isEmpty else { return }
                index.indexSearchableItems(items) { _ in }
            }
        }
    }

    /// The stored document's file path carried by a tapped Spotlight result, or
    /// nil when the activity is not a Spotlight open.
    static func documentPath(from activity: NSUserActivity) -> String? {
        guard activity.activityType == CSSearchableItemActionType else { return nil }
        return activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
    }
}
