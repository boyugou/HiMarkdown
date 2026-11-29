import Foundation

/// Creates new Markdown files in the workspace folder, picking a non-colliding
/// name. Pure file-system logic over an injectable `FileManager` so the naming
/// and creation behavior is unit-testable against a temporary directory.
enum WorkspaceFileCreation {
    /// Returns a URL for a new `.md` file in `directory` whose name does not
    /// collide with an existing entry: `Untitled.md`, then `Untitled 2.md`,
    /// `Untitled 3.md`, … .
    static func uniqueMarkdownURL(
        in directory: URL,
        baseName: String = "Untitled",
        fileManager: FileManager = .default
    ) -> URL {
        let first = directory.appendingPathComponent("\(baseName).md")
        if !fileManager.fileExists(atPath: first.path) { return first }
        var index = 2
        while true {
            let candidate = directory.appendingPathComponent("\(baseName) \(index).md")
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    /// Creates an empty Markdown file at a unique name in `directory` and
    /// returns its URL. Throws if the write fails.
    @discardableResult
    static func createMarkdownFile(
        in directory: URL,
        baseName: String = "Untitled",
        fileManager: FileManager = .default
    ) throws -> URL {
        let url = uniqueMarkdownURL(in: directory, baseName: baseName, fileManager: fileManager)
        try Data().write(to: url)
        return url
    }
}
