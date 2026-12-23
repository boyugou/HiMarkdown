import AppKit

/// The caret and the place in the text where someone stopped, in terms that
/// hold in another window and after a relaunch.
struct EditorDocumentPosition: Codable, Equatable, Sendable {
    /// Location and length of each selected range.
    var selection: [[Int]]
    /// The line at the reference point of the viewport and its distance from
    /// the top edge. Missing when the text was at its start.
    var line: Int?
    var offsetInLine = 0
    var distanceFromTop = 0.0
    var horizontalOrigin = 0.0

    init(_ presentation: EditorTabPresentation) {
        selection = presentation.ranges.map { [$0.rangeValue.location, $0.rangeValue.length] }
        guard let anchor = presentation.viewport.anchor else { return }
        line = anchor.sourceLine
        offsetInLine = anchor.offsetInLine
        distanceFromTop = anchor.yInViewport
        horizontalOrigin = anchor.horizontalOrigin
    }

    /// The file can have changed in the meantime; the editor clamps the ranges
    /// to the text it has.
    var ranges: [NSValue] {
        let ranges = selection.filter { $0.count == 2 && $0[0] >= 0 && $0[1] >= 0 }
            .map { NSValue(range: NSRange(location: $0[0], length: $0[1])) }
        return ranges.isEmpty ? [NSValue(range: NSRange(location: 0, length: 0))] : ranges
    }

    var viewport: EditorTabViewport {
        EditorTabViewport(
            origin: .zero,
            anchor: line.map {
                .init(
                    sourceLine: $0, offsetInLine: offsetInLine, affinity: .downstream,
                    yInViewport: distanceFromTop, horizontalOrigin: horizontalOrigin
                )
            },
            layout: nil
        )
    }
}

/// Reads the positions of a window's documents from its editor and hands it
/// those of documents that come from another window or from the last launch.
@MainActor
final class EditorDocumentPositions {
    weak var editor: MarkdownTextViewContainer?
    private var waiting: [UUID: EditorDocumentPosition] = [:]

    func restore(_ position: EditorDocumentPosition?, for sessionID: UUID) {
        waiting[sessionID] = position
    }

    func take(for sessionID: UUID?) -> EditorDocumentPosition? {
        sessionID.flatMap { waiting.removeValue(forKey: $0) }
    }

    func position(for sessionID: UUID) -> EditorDocumentPosition? {
        waiting[sessionID] ?? editor?.presentation(for: sessionID).map(EditorDocumentPosition.init)
    }
}
