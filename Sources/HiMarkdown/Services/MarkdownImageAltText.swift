import Foundation

enum MarkdownImageAltText {
    static func normalized(_ text: String?, fallback: String = "image") -> String {
        guard let normalized = normalizedOptional(text) else {
            return fallback
        }

        return normalized
    }

    static func normalizedOptional(_ text: String?) -> String? {
        guard let text else {
            return nil
        }

        let collapsedWhitespace = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !collapsedWhitespace.isEmpty else {
            return nil
        }

        return collapsedWhitespace
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }
}
