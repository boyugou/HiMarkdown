import Foundation
import MarkdownCore

/// The grid and export use the same cell boundaries. Remove the pipe escape
/// before inline rendering, leaving other Markdown escapes for each emitter.
public enum MarkdownExportTableRowSplitter {
    public static func splitTableRow(_ row: String) -> [String] {
        MarkdownTableRow(row).cells.map { cell in
            cell.replacingOccurrences(of: "\\|", with: "|", options: .literal)
        }
    }
}
