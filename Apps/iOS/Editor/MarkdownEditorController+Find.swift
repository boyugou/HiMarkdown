import EditorKit
import MarkdownCore
import UIKit

/// Gives the system find panel the text people see. Hidden link addresses
/// would otherwise be counted, highlighted as empty boxes and rewritten by
/// Replace All. Highlighting and scrolling stay with the text view.
@MainActor
final class MarkdownDocumentSearch: NSObject, @preconcurrency UITextSearching {
    typealias DocumentIdentifier = AnyHashable?

    private weak var controller: MarkdownEditorController?
    private var textView: MarkdownTextView? { controller?.textView }

    init(controller: MarkdownEditorController) { self.controller = controller }

    var selectedTextRange: UITextRange? { textView?.selectedTextRange }
    var supportsTextReplacement: Bool { textView?.isEditable == true }

    func compare(_ foundRange: UITextRange, toRange: UITextRange, document: AnyHashable??) -> ComparisonResult {
        textView?.compare(foundRange, toRange: toRange, document: document) ?? .orderedSame
    }

    func performTextSearch(
        queryString string: String, options: UITextSearchOptions,
        resultAggregator aggregator: UITextSearchAggregator<AnyHashable?>
    ) {
        defer { aggregator.finishedSearching() }
        guard let controller, let textView else { return }
        for match in controller.searchMatches(of: string, options: options) {
            guard let range = textView.textRange(forSourceRange: match) else { continue }
            aggregator.foundRange(range, searchString: string, document: nil)
        }
    }

    func decorate(foundTextRange: UITextRange, document: AnyHashable??, usingStyle style: UITextSearchFoundTextStyle) {
        textView?.decorate(foundTextRange: foundTextRange, document: document, usingStyle: style)
    }

    func clearAllDecoratedFoundText() { textView?.clearAllDecoratedFoundText() }

    func shouldReplace(foundTextRange: UITextRange, document: AnyHashable??, withText text: String) -> Bool {
        textView?.isEditable == true
    }

    func replace(foundTextRange: UITextRange, document: AnyHashable??, withText text: String) {
        guard let controller, let textView else { return }
        let found = NSRange(
            location: textView.offset(from: textView.beginningOfDocument, to: foundTextRange.start),
            length: textView.offset(from: foundTextRange.start, to: foundTextRange.end)
        )
        guard let words = textView.words(in: found) else { return }
        // Saving an open table cell can move the match.
        let location = controller.commitActiveCellEditor(preservingLocation: found.location)
        let current = NSRange(location: location, length: found.length)
        guard textView.words(in: current) == words, let range = textView.textRange(forSourceRange: current) else {
            textView.findInteraction?.activeFindSession?.invalidateFoundResults()
            return
        }
        textView.replace(foundTextRange: range, document: document, withText: text)
    }

    func replaceAll(queryString: String, options: UITextSearchOptions, withText text: String) {
        controller?.replaceAllMatches(of: queryString, options: options, with: text)
        textView?.findInteraction?.activeFindSession?.invalidateFoundResults()
    }

    func willHighlight(foundTextRange: UITextRange, document: AnyHashable??) {
        textView?.willHighlight(foundTextRange: foundTextRange, document: document)
    }

    func scrollRangeToVisible(_ range: UITextRange, inDocument document: AnyHashable??) {
        textView?.scrollRangeToVisible(range, inDocument: document)
    }
}

private extension MarkdownTextView {
    func words(in range: NSRange) -> String? {
        guard range.location >= 0, NSMaxRange(range) <= textStorage.length else { return nil }
        return (textStorage.string as NSString).substring(with: range)
    }
}

extension MarkdownEditorController {
    func searchMatches(of query: String, options: UITextSearchOptions) -> [NSRange] {
        let parsed = parseCache.current()
        let wordMatch: MarkdownVisibleTextSearch.WordMatch = switch options.wordMatchMethod {
        case .startsWith: .startsWith
        case .fullWord: .fullWord
        default: .contains
        }
        return MarkdownVisibleTextSearch.matches(
            of: query,
            in: parsed.document,
            nestedSpans: parsed.nestedEmphasis + parsed.nestedLinks,
            options: options.stringCompareOptions,
            wordMatch: wordMatch
        )
    }

    /// One edit from the first match to the last, with its own inverse. The
    /// native inverse would select that whole span, and the next keystroke
    /// would delete everything between the matches.
    func replaceAllMatches(of query: String, options: UITextSearchOptions, with replacement: String) {
        commitActiveCellEditor()
        if textView.markedTextRange != nil { textView.unmarkText() }
        guard textView.isEditable else { return }
        let matches = searchMatches(of: query, options: options)
        guard let first = matches.first, let last = matches.last else { return }
        let source = textView.textStorage.string as NSString
        let caret = textView.selectedRange.location
        var result = ""
        var cursor = first.location
        var displacement = 0
        for match in matches {
            result += source.substring(with: NSRange(location: cursor, length: match.location - cursor)) + replacement
            cursor = NSMaxRange(match)
            if match.location < caret {
                displacement += replacement.utf16.count - min(match.length, caret - match.location)
            }
        }
        performEdit(
            range: NSUnionRange(first, last),
            replacement: result,
            from: EditUndoDestination(location: caret),
            to: EditUndoDestination(location: caret + displacement),
            manager: textView.undoManager,
            revealSelection: false
        )
    }
}
