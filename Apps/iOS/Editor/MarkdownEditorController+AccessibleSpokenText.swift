import MarkdownCore
import MarkdownRender
import UIKit

extension MarkdownAccessibleSpokenText.Labels {
    static let iOS = MarkdownAccessibleSpokenText.Labels(
        emptyImagePlaceholder: nil,
        codeBlock: NSLocalizedString("Code block", comment: ""),
        languageCodeBlockFormat: NSLocalizedString("%@ code block", comment: ""),
        mermaidDiagramPlaceholder: NSLocalizedString("Mermaid diagram", comment: ""),
        mathFormula: NSLocalizedString("Math formula", comment: ""),
        tableSummaryFormat: NSLocalizedString("Table, %1$d rows, %2$d columns", comment: ""),
        tableRowFormat: NSLocalizedString("Row %d", comment: ""),
        tableEmptyCell: NSLocalizedString("empty", comment: ""),
        footnoteFormat: NSLocalizedString("footnote %d", comment: "")
    )
}

extension MarkdownEditorController {
    /// UIKit reads the full attributed value, including hidden markup and image
    /// data. Substitute spoken labels from the end so source offsets stay valid.
    func accessibilitySpokenValue() -> NSAttributedString? {
        let source = textView.textStorage.string as NSString
        let document = parsedDocument(for: source as String)
        let full = NSRange(location: 0, length: source.length)
        let substitutions = MarkdownAccessibleSpokenText.substitutions(
            in: document,
            source: source,
            containedIn: full,
            labels: .iOS,
            missingPicture: { textView.textStorage.missingPicture(in: $0)?.spokenText }
        )
        guard !substitutions.isEmpty else { return nil }
        let result = NSMutableAttributedString(attributedString: textView.attributedText)
        for substitution in substitutions.sorted(by: { $0.range.location > $1.range.location }) {
            guard NSMaxRange(substitution.range) <= result.length else { continue }
            result.replaceCharacters(in: substitution.range, with: substitution.spokenText)
        }
        return result
    }
}
