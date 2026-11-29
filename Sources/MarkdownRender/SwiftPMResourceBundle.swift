import Foundation

/// Locates a SwiftPM-generated resource bundle by probing explicit candidate
/// roots instead of using the generated `Bundle.module`.
///
/// `Bundle.module` `fatalError`s unless the bundle sits at the `.app` root or at
/// the absolute build path it bakes into the binary, so it traps in a packaged
/// macOS app (resource bundles live under `Contents/Resources`) and leaks the
/// build machine's path. Probing resolves the same bundle in `swift test`,
/// `swift run`, the packaged macOS app, and the iOS app.
///
/// SwiftPM emits each bundle with its own `Info.plist`, so a plain
/// `Bundle(url:)` loads it and `Bundle.url(forResource:)` resolves files inside
/// regardless of the platform's bundle layout.
public enum SwiftPMResourceBundle {
    /// Anchor for `Bundle(for:)`: the module bundle is the test bundle under
    /// `swift test` (where `Bundle.main` is the xctest tool) and the app
    /// everywhere else.
    private final class Anchor {}

    /// The loaded bundle named `bundleName` (for example
    /// `HiMarkdown_MarkdownRender.bundle`), or `nil` when no candidate root
    /// holds it.
    public static func locate(_ bundleName: String) -> Bundle? {
        locate(bundleName, in: candidateRoots())
    }

    static func locate(_ bundleName: String, in roots: [URL]) -> Bundle? {
        for root in roots {
            if let bundle = Bundle(url: root.appendingPathComponent(bundleName, isDirectory: true)) {
                return bundle
            }
        }
        return nil
    }

    private static func candidateRoots() -> [URL] {
        let moduleBundle = Bundle(for: Anchor.self)
        return [
            Bundle.main.resourceURL,
            Bundle.main.bundleURL,
            Bundle.main.bundleURL.deletingLastPathComponent(),
            Bundle.main.executableURL?.deletingLastPathComponent(),
            moduleBundle.resourceURL,
            moduleBundle.bundleURL,
            moduleBundle.bundleURL.deletingLastPathComponent(),
        ].compactMap { $0 }
    }
}
