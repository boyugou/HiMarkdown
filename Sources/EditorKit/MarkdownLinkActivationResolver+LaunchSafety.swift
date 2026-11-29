import Foundation
import UniformTypeIdentifiers

extension MarkdownLinkActivationResolver {
    /// Extensions whose default handler starts code but that have no dependable
    /// type conformance: installers, automation bundles, Terminal scripts, disk
    /// images, and archives that run.
    private static let codeExtensions: Set<String> = [
        "app", "command", "tool", "terminal", "pkg", "mpkg", "workflow", "action",
        "scpt", "scptd", "applescript", "jar", "dmg",
    ]

    private static let codeTypes: [UTType] = [
        .application, .applicationBundle, .executable, .unixExecutable, .script,
    ]

    /// Whether handing `url` to the system opener would start code rather than
    /// show a document: an application bundle, an executable file, a script, or
    /// an installer. A Markdown file can name any path on the machine as a link
    /// target, so a single click must never run one; callers reveal such a target
    /// in Finder instead. Web and mail URLs never count.
    public static func launchesCode(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let pathExtension = url.pathExtension.lowercased()
        if codeExtensions.contains(pathExtension) { return true }
        if let type = UTType(filenameExtension: pathExtension),
           codeTypes.contains(where: { type.conforms(to: $0) }) {
            return true
        }
        let values = try? url.resourceValues(forKeys: [.isApplicationKey, .isDirectoryKey, .isExecutableKey])
        if values?.isApplication == true { return true }
        return values?.isDirectory == false && values?.isExecutable == true
    }
}
