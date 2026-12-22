import AppKit
import EditorKit
import MarkdownCore

extension MarkdownTextViewContainer {
    /// Deletes the word beside the caret as it is displayed. The text view reads the source, where
    /// a closing `~~` or a backtick is a word of its own, and would delete only that.
    func deleteDisplayedWord(forward: Bool) -> Bool {
        guard !sourceCodeMode, let caret = singleSelectedRange()?.location, singleSelectedRange()?.length == 0,
              let storage = textView.textStorage else { return false }
        let source = storage.string as NSString
        let line = source.paragraphRange(for: NSRange(location: caret, length: 0))
        guard line.length > 0, let (_, spans) = inlineSelectionContext(for: line, includingInside: true),
              let range = displayedWord(besides: caret, forward: forward, line: line, spans: spans, source: source)
        else { return false }
        if deleteFormattedText(in: range) { return true }
        let native = storage.nextWord(from: caret, forward: forward)
        guard range != NSRange(location: min(native, caret), length: abs(native - caret)) else { return false }
        apply(MarkdownBlockEdit(
            replacementRange: range, replacementString: "",
            selectedRangeAfterEdit: NSRange(location: range.location, length: 0)
        ))
        return true
    }

    /// Nil when the line shows no text on that side of the caret, or when the caret is in markup
    /// that it reveals, such as the address of a link. There the source is what is displayed.
    private func displayedWord(
        besides caret: Int, forward: Bool, line: NSRange, spans: [MarkdownSpan], source: NSString
    ) -> NSRange? {
        var hidden = IndexSet()
        var drawn: [NSRange] = []
        for span in spans where span.contentRange.length < span.sourceRange.length {
            let whole = span.sourceRange
            let touches = whole.location <= caret && caret <= NSMaxRange(whole)
            if touches, !forward, caret == NSMaxRange(whole), case .link = span.kind { return nil }
            switch span.kind {
            case .image where touches: return nil
            case .image, .inlineMath where !touches: drawn.append(whole)
            default:
                for markup in [span.openingMarkupRange, span.closingMarkupRange] where markup.length > 0 {
                    if markup.location < caret, caret < NSMaxRange(markup) { return nil }
                    hidden.insert(integersIn: markup.location..<NSMaxRange(markup))
                }
            }
        }

        let side = forward ? caret..<NSMaxRange(line) : line.location..<caret
        let text = NSMutableString()
        /// The place in the source of each UTF-16 unit of `text`.
        var places: [NSRange] = []
        var location = side.lowerBound
        while location < side.upperBound {
            if let picture = drawn.first(where: { NSLocationInRange(location, $0) }) {
                text.append("\u{FFFC}")
                places.append(picture)
                location = NSMaxRange(picture)
                continue
            }
            if !hidden.contains(location) {
                text.append(source.substring(with: NSRange(location: location, length: 1)))
                places.append(NSRange(location: location, length: 1))
            }
            location += 1
        }
        guard text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted).location != NSNotFound
        else { return nil }

        var word = NSAttributedString(string: text as String)
            .nextWord(from: forward ? 0 : text.length, forward: forward)
        // A picture or formula is deleted alone, never together with the word behind it.
        let passed = forward ? NSRange(location: 0, length: word) : NSRange(location: word, length: text.length - word)
        let picture = text.range(of: "\u{FFFC}", options: forward ? [] : .backwards, range: passed)
        if picture.location != NSNotFound {
            let between = forward
                ? NSRange(location: 0, length: picture.location)
                : NSRange(location: NSMaxRange(picture), length: text.length - NSMaxRange(picture))
            let isBeside = text.substring(with: between).allSatisfy(\.isWhitespace)
            word = forward == isBeside ? NSMaxRange(picture) : picture.location
        }
        if forward {
            guard word > 0 else { return nil }
            return NSRange(location: caret, length: NSMaxRange(places[word - 1]) - caret)
        }
        guard word < places.count else { return nil }
        return NSRange(location: places[word].location, length: caret - places[word].location)
    }
}
