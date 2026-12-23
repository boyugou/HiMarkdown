import AppIntents
import Foundation
import PlatformKit

/// A Shortcuts-visible reference to a document in the local store, backing
/// `OpenMarkdownDocumentIntent`'s parameter. `id` is the file's path (stable
/// across a single run; a rename changes it, same as `SpotlightIndexer`'s own
/// path-keyed identifiers).
struct MarkdownDocumentEntity: AppEntity, Identifiable {
    let id: String
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Markdown Document" }
    static var defaultQuery: MarkdownDocumentQuery { MarkdownDocumentQuery() }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct MarkdownDocumentQuery: EntityStringQuery {
    func entities(for identifiers: [MarkdownDocumentEntity.ID]) async throws -> [MarkdownDocumentEntity] {
        let paths = Set(identifiers)
        return Self.allDocuments().filter { paths.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [MarkdownDocumentEntity] {
        Self.allDocuments().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [MarkdownDocumentEntity] {
        Self.allDocuments()
    }

    /// Every `.md` document under the local store root, recursively —
    /// mirrors `SpotlightIndexer.buildItems`'s enumeration shape.
    private static func allDocuments(fileManager: FileManager = .default) -> [MarkdownDocumentEntity] {
        let root = MyFilesStore.documentsRoot
        guard let enumerator = fileManager.enumerator(
            at: root, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var entities: [MarkdownDocumentEntity] = []
        for case let url as URL in enumerator {
            guard MarkdownFileTypes.isDocument(url) else { continue }
            entities.append(MarkdownDocumentEntity(
                id: url.path,
                name: url.deletingPathExtension().lastPathComponent
            ))
        }
        return entities
    }
}
