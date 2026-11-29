import Foundation

extension EditorPreferences {
    /// Where save panels start when exporting. Automatic uses the document's
    /// folder for saved files and Downloads for untitled documents.
    static let exportDefaultFolderKey = "hiMarkdownExportDefaultFolder"
    static let defaultExportDefaultFolder = ExportDefaultFolder.automatic
}

enum ExportDefaultFolder: String, CaseIterable, Identifiable {
    case automatic
    case documentFolder
    case askEveryTime

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return L("Auto")
        case .documentFolder: return L("Document folder")
        case .askEveryTime: return L("Ask every time")
        }
    }

    func directoryURL(for documentURL: URL?) -> URL? {
        switch self {
        case .automatic:
            if let documentURL {
                return documentURL.deletingLastPathComponent()
            }
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        case .documentFolder:
            return documentURL?.deletingLastPathComponent()
        case .askEveryTime:
            return nil
        }
    }
}
