import Foundation

/// One row in the My Files browser: a Markdown document or a folder inside the
/// app's local store. Value type so the browser can diff and re-sort cheaply.
struct MyFilesItem: Identifiable, Hashable, Sendable {
    let url: URL
    let isDirectory: Bool
    let modifiedDate: Date
    /// Byte size for a document; for a folder this is its direct child count.
    let size: Int

    var id: URL { url }

    /// The name shown to the user: a folder keeps its name; a document drops the
    /// `.md` extension (the source stays `.md` on disk).
    var displayName: String {
        isDirectory ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
    }

    /// Relative components within this item. An open document can be affected
    /// by a change to the file itself or to any of its parent folders.
    func relativePath(to document: URL) -> [String]? {
        let base = url.standardizedFileURL.pathComponents
        let path = document.standardizedFileURL.pathComponents
        guard path.starts(with: base), isDirectory || path.count == base.count else { return nil }
        return Array(path.dropFirst(base.count))
    }

    /// A short secondary line: "N items" for a folder; for a document the modified
    /// time today, "Yesterday", or a date — the useful, Files-app-like signal
    /// rather than a raw byte count.
    func subtitle(childCount: Int? = nil) -> String {
        if isDirectory {
            let n = childCount ?? size
            return n == 1
                ? NSLocalizedString("1 item", comment: "")
                : String(format: NSLocalizedString("%d items", comment: ""), n)
        }
        let calendar = Calendar.current
        if calendar.isDateInToday(modifiedDate) {
            return DateFormatter.localizedString(from: modifiedDate, dateStyle: .none, timeStyle: .short)
        }
        if calendar.isDateInYesterday(modifiedDate) {
            return NSLocalizedString("Yesterday", comment: "")
        }
        return DateFormatter.localizedString(from: modifiedDate, dateStyle: .medium, timeStyle: .none)
    }
}

/// How the browser orders items. Folders always sort ahead of documents.
enum MyFilesSort: String, CaseIterable {
    case name
    case modified
    case size

    var title: String {
        switch self {
        case .name: return NSLocalizedString("Name", comment: "")
        case .modified: return NSLocalizedString("Date Modified", comment: "")
        case .size: return NSLocalizedString("Size", comment: "")
        }
    }
}
