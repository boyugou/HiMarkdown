import Foundation

enum MarkdownImportedImageReference {
    static func markup(relativePath: String, fallbackAltStem: String, selectedAltText: String? = nil) -> String {
        let alt = MarkdownImageAltText.normalizedOptional(selectedAltText)
            ?? MarkdownImageAltText.normalized(fallbackAltStem)
        let encoded = relativePath
            .addingPercentEncoding(withAllowedCharacters: .hiMarkdownURLPathAllowed) ?? relativePath
        return "![\(alt)](\(encoded))"
    }
}
