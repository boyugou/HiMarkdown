import Foundation

/// Locates the vendored MathJax JS bundle shipped in the MarkdownRender
/// package's own resource bundle (see ``SwiftPMResourceBundle``).
public enum MarkdownRenderResource {
    private static let resourceBundleName = "HiMarkdown_MarkdownRender.bundle"

    public static func url(_ name: String, withExtension ext: String) -> URL? {
        SwiftPMResourceBundle.locate(resourceBundleName)?.url(forResource: name, withExtension: ext)
    }
}
