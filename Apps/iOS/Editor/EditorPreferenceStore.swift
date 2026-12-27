import EditorKit
import Foundation
import MarkdownRender

/// Persists the small set of reader-adjustable editor preferences (currently the
/// body text size) in `UserDefaults`, so a chosen size survives relaunches and
/// applies to every document.
///
/// These keys are intentionally independent of the Mac editor's
/// `EditorPreferences`: each app runs in its own `UserDefaults` domain, settings
/// do not sync across platforms (a v1 non-goal — no cloud, no account), and this
/// touch surface exposes only a subset of the Mac settings. The key names are not
/// meant to match the Mac's, and aligning them would couple two stores that never
/// read each other. Choose a `himarkdown.`-prefixed key for any new entry here.
enum EditorPreferenceStore {
    private static let bodyFontSizeKey = "himarkdown.bodyFontSize"

    static var bodyFontSize: Double {
        get {
            let stored = UserDefaults.standard.double(forKey: bodyFontSizeKey)
            guard stored > 0 else { return EditorRenderSettings.default.bodyFontSize }
            return min(max(stored, minBodyFontSize), maxBodyFontSize)
        }
        set { UserDefaults.standard.set(newValue, forKey: bodyFontSizeKey) }
    }

    /// Render settings reflecting the stored preferences over the defaults.
    static var renderSettings: EditorRenderSettings {
        EditorRenderSettings(
            bodyFontSize: bodyFontSize,
            lineHeightMultiple: EditorRenderSettings.default.lineHeightMultiple
        )
    }

    /// Allowed body-size bounds for the reader control.
    static let minBodyFontSize = EditorRenderSettings.fontSizeRange.lowerBound
    static let maxBodyFontSize = EditorRenderSettings.fontSizeRange.upperBound

    private static let lastOpenedDocumentKey = "himarkdown.lastOpenedDocument"

    /// The most recently opened document as a `DocumentReference`, so a regular-width
    /// (iPad) launch can resume it beside the sidebar — the detail is never empty,
    /// so the split tiles immediately instead of flashing an overlay.
    static var lastOpenedDocument: String? {
        get { UserDefaults.standard.string(forKey: lastOpenedDocumentKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastOpenedDocumentKey) }
    }

    private static let loadRemoteImagesKey = "himarkdown.loadRemoteImages"

    /// Whether `http`/`https` images are fetched and shown inline. On by default;
    /// each fetch contacts the image's host (revealing the device IP and that the
    /// document was opened), so it can be turned off for privacy.
    static var loadRemoteImages: Bool {
        get { UserDefaults.standard.object(forKey: loadRemoteImagesKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: loadRemoteImagesKey) }
    }

    private static let outlineVisibleKey = "himarkdown.outlineVisible"

    /// Whether the document outline panel is shown beside the editor (regular
    /// width). Off by default; persisted so it stays open across documents.
    static var outlineVisible: Bool {
        get { UserDefaults.standard.bool(forKey: outlineVisibleKey) }
        set { UserDefaults.standard.set(newValue, forKey: outlineVisibleKey) }
    }

    private static let accentColorIDKey = SharedAccentColor.accentColorIDKey

    /// The chosen brand accent preset id (see `MarkdownAccent`). Defaults to the
    /// app icon's teal. Mirrored into the App Group suite so the share extension
    /// (a separate process) can tint its sheet with the same accent.
    static var accentColorID: String {
        get { UserDefaults.standard.string(forKey: accentColorIDKey) ?? MarkdownAccent.default.id }
        set {
            UserDefaults.standard.set(newValue, forKey: accentColorIDKey)
            UserDefaults(suiteName: ShareInboxContainer.appGroupIdentifier)?
                .set(newValue, forKey: accentColorIDKey)
        }
    }

    /// Pushes the current accent into the App Group suite, so the extension picks
    /// up a choice made before this mirror existed. Cheap; called at launch.
    static func mirrorAccentToAppGroup() {
        UserDefaults(suiteName: ShareInboxContainer.appGroupIdentifier)?
            .set(accentColorID, forKey: accentColorIDKey)
    }

    private static let correctsSpellingKey = "himarkdown.correctsSpelling"

    /// Whether the keyboard may replace a misspelled word as you type. On by
    /// default: a phone keyboard depends on it, the change is visible and one
    /// Delete takes it back, and it stops wherever text has to stay as typed.
    static var correctsSpelling: Bool {
        get { UserDefaults.standard.object(forKey: correctsSpellingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: correctsSpellingKey) }
    }

    private static let smartPunctuationKey = "himarkdown.smartPunctuation"

    /// Whether typed straight quotes / hyphens convert to curly quotes and
    /// dashes as you type. Off by default, matching the Mac editor — it silently
    /// alters the literal source, so it is opt-in rather than forced on.
    static var smartPunctuation: Bool {
        get { UserDefaults.standard.bool(forKey: smartPunctuationKey) }
        set { UserDefaults.standard.set(newValue, forKey: smartPunctuationKey) }
    }

    private static let movedLinksKey = "himarkdown.movedLinks"

    /// What happens to the links in other notes when a note is renamed or moved.
    static var movedLinks: MovedLinksPolicy {
        get { UserDefaults.standard.string(forKey: movedLinksKey).flatMap(MovedLinksPolicy.init) ?? .ask }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: movedLinksKey) }
    }

    private static let preferEmDashesKey = "himarkdown.preferEmDashes"

    /// Whether typed `--` upgrades toward an em dash (versus stopping at en).
    static var preferEmDashes: Bool {
        get { UserDefaults.standard.bool(forKey: preferEmDashesKey) }
        set { UserDefaults.standard.set(newValue, forKey: preferEmDashesKey) }
    }
}
