import Foundation

/// The document put into the list on the first launch. It asks the person to try the
/// editor on the page itself and shows what a document can hold. It is a real file that
/// can be changed, renamed and deleted; once deleted it does not return.
@MainActor
enum WelcomeDocument {
    private static let didSeedKey = "himarkdown.didSeedWelcome"

    /// Writes the welcome document into `root` exactly once, sets it as the
    /// last-opened document so a regular-width launch resumes it beside the
    /// sidebar, and returns its URL (nil when already seeded or on write
    /// failure). Idempotent: the flag is set whether or not the file already
    /// existed, so a deleted welcome is not recreated.
    @discardableResult
    static func seedIfFirstLaunch(
        into root: URL,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) -> URL? {
        guard !defaults.bool(forKey: didSeedKey) else { return nil }
        defaults.set(true, forKey: didSeedKey)

        let url = root.appendingPathComponent(fileName)
        let body = body
        guard !body.isEmpty, !fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            try Data(body.utf8).write(to: url, options: .atomic)
        } catch {
            return nil
        }
        EditorPreferenceStore.lastOpenedDocument = DocumentReference.string(for: url)
        return url
    }

    /// Localized base filename plus the always-`.md` extension.
    static var fileName: String {
        let base = NSLocalizedString("Welcome", comment: "Welcome document filename")
        return base + ".md"
    }

    /// `Welcome.markdown` in the person's language, or in English.
    static var body: String {
        Bundle.main.url(forResource: "Welcome", withExtension: "markdown")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
