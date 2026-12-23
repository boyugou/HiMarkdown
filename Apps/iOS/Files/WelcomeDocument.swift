import Foundation

/// The Markdown document seeded into the local store on first launch, so a new
/// reader opens to something inviting that also shows what the editor renders —
/// headings, emphasis, lists and tasks, a code block, a table, and math —
/// rather than an empty file list.
///
/// The filename is localized (the document is a real file the reader owns and
/// can rename or delete); the body stays English prose, like sample content,
/// since localizing a full Markdown showcase across every supported language is
/// out of proportion to a one-time seed. Seeding is gated on a `UserDefaults`
/// flag and never resurrects a deleted welcome.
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
        guard !fileManager.fileExists(atPath: url.path) else { return nil }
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

    static let body = """
    # Welcome to Hi Markdown

    A calm place to write in Markdown. What you type stays plain text — the \
    formatting renders right where you wrote it, so the source is always exactly \
    what you see.

    ## Writing

    Make a word **bold** or *italic*, mark a change with ~~strikethrough~~, or \
    drop in some `inline code`. Wrap a phrase in a [link](https://github.com/boyugou/HiMarkdown) \
    and it becomes tappable while the source stays readable.

    > A blockquote sits in its own lane, with a soft rule down the side.

    ## Lists and tasks

    - A bullet for a quick thought
    - Another one
      - Indent to nest

    A checklist tracks what is done:

    - [x] Open Hi Markdown
    - [ ] Write something of your own
    - [ ] Make it yours

    ## Code

    Fenced blocks keep a monospaced style and a language label:

    ```swift
    func greet(name: String) -> String {
        let greeting = "Hi, " + name
        return greeting
    }
    ```

    ## Tables

    | Feature   | Where it shows  |
    | --------- | --------------- |
    | Headings  | Larger, bolder  |
    | Emphasis  | Right in a line |
    | Math      | Inline or block |

    ## Math

    Inline math like $e^{i\\pi} + 1 = 0$ renders in place, and a display equation \
    stands on its own:

    $$
    \\int_0^1 x^2 \\, dx = \\frac{1}{3}
    $$

    ---

    Tap **+** to start a new document, or just edit this one. It is yours now.

    """
}
