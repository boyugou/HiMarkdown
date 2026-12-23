import Foundation
import MarkdownCore

/// What a PDF file says about itself, from the front matter of the document.
public struct PDFDocumentInformation: Equatable, Sendable {
    public var title: String
    public var author: String?
    public var subject: String?
    public var keywords: [String]

    /// `title` stands in for a document whose front matter has none.
    public init(source: String, title: String) {
        let source = source as NSString
        func value(_ key: String) -> String? {
            let values = MarkdownFrontMatter.values(forKey: key, in: source)
            return values.isEmpty ? nil : values.joined(separator: ", ")
        }
        self.title = value("title") ?? title
        author = value("author")
        subject = value("subject")
        let keywords = MarkdownFrontMatter.values(forKey: "keywords", in: source)
        self.keywords = keywords.isEmpty ? MarkdownFrontMatter.values(forKey: "tags", in: source) : keywords
    }
}
