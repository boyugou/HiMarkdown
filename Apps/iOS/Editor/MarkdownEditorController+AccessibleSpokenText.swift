import Foundation
import MarkdownCore

extension MarkdownAccessibleSpokenText.Labels {
    static let iOS = MarkdownAccessibleSpokenText.Labels(
        emptyImagePlaceholder: nil,
        codeBlock: NSLocalizedString("Code block", comment: ""),
        languageCodeBlockFormat: NSLocalizedString("%@ code block", comment: ""),
        mermaidDiagramPlaceholder: NSLocalizedString("Mermaid diagram", comment: ""),
        mathFormula: NSLocalizedString("Math formula", comment: ""),
        tableSummaryFormat: NSLocalizedString("Table, %1$d rows, %2$d columns", comment: ""),
        tableRowFormat: NSLocalizedString("Row %d", comment: ""),
        tableEmptyCell: NSLocalizedString("empty", comment: "")
    )
}
