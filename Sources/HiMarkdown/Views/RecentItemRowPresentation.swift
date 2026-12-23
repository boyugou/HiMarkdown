import Foundation

struct RecentItemRowPresentation: Equatable {
    let fileName: String
    let parentFolderName: String
    let accessibilityLabel: String
    let helpText: String

    init(url: URL, isFolder: Bool = false) {
        fileName = url.lastPathComponent
        let parentURL = url.deletingLastPathComponent()
        let parentName = parentURL.path == "/" ? "/" : parentURL.lastPathComponent
        parentFolderName = parentName.isEmpty ? "/" : parentName
        accessibilityLabel = String(
            format: L(isFolder ? "Open recent folder %@ in %@" : "Open recent document %@ from %@"),
            fileName, parentFolderName
        )
        helpText = String(format: L("Open %@"), url.path)
    }
}
