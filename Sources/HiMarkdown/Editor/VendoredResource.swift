import Foundation
import MarkdownRender

/// The executable target's own SwiftPM resource bundle: the Mermaid bundle, the
/// acknowledgements text, and the `.lproj` localization tables. Resolved
/// through ``SwiftPMResourceBundle`` rather than the generated `Bundle.module`,
/// which traps in the packaged app.
enum VendoredResource {
    private static let resourceBundleName = "HiMarkdown_HiMarkdown.bundle"

    static func resourceBundle() -> Bundle? {
        SwiftPMResourceBundle.locate(resourceBundleName)
    }

    static func url(_ name: String, withExtension ext: String) -> URL? {
        resourceBundle()?.url(forResource: name, withExtension: ext)
    }
}
