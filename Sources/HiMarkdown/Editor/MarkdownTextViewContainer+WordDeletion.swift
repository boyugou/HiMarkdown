import AppKit
import EditorKit
import MarkdownCore

extension MarkdownTextViewContainer {
    /// Deletes the word beside the caret as it is displayed. The text view reads the source, where
    /// a closing `~~` or a backtick is a word of its own, and would delete only that.
    func deleteDisplayedWord(forward: Bool) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(), selection.length == 0,
              let storage = textView.textStorage else { return false }
        let caret = selection.location
        guard let range = displayedWord(beside: caret, forward: forward) else { return false }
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
    func displayedWord(beside caret: Int, forward: Bool) -> NSRange? {
        let source = textView.string as NSString
        let line = source.paragraphRange(for: NSRange(location: caret, length: 0))
        guard line.length > 0, let (_, spans) = inlineSelectionContext(for: line, includingInside: true)
        else { return nil }
        let side = forward
            ? NSRange(location: caret, length: NSMaxRange(line) - caret)
            : NSRange(location: line.location, length: caret - line.location)
        guard side.length > 0 else { return nil }
        var changes: [(range: NSRange, attachment: Bool)] = []
        for span in spans where span.contentRange.length < span.sourceRange.length {
            let whole = span.sourceRange
            let touches = whole.location <= caret && caret <= NSMaxRange(whole)
            if touches, !forward, caret == NSMaxRange(whole), case .link = span.kind,
               !textView.isConcealedMarkup(at: caret - 1) { return nil }
            if touches, case .image = span.kind { return nil }
            guard NSIntersectionRange(side, whole).length > 0 else { continue }
            switch span.kind {
            case .image where !touches, .inlineMath where !touches: changes.append((whole, true))
            default:
                for markup in [span.concealedOpeningRange, span.closingMarkupRange] where markup.length > 0 {
                    if markup.location < caret, caret < NSMaxRange(markup) { return nil }
                    changes.append((markup, false))
                }
            }
        }
        // Nested spans can be out of order. Copy literal runs intact so AppKit
        // sees real words, including letters that need two UTF-16 code units.
        changes.sort {
            if $0.range.location == $1.range.location { return $0.range.length > $1.range.length }
            return $0.range.location < $1.range.location
        }
        let text = NSMutableString()
        var runs: [(start: Int, source: NSRange, attachment: Bool)] = []
        var next = side.location
        func copyText(until end: Int) {
            guard next < end else { return }
            let range = NSRange(location: next, length: end - next)
            runs.append((text.length, range, false))
            text.append(source.substring(with: range))
        }
        for (range, attachment) in changes {
            let clipped = NSIntersectionRange(side, range)
            guard clipped.length > 0, NSMaxRange(clipped) > next else { continue }
            copyText(until: clipped.location)
            if attachment {
                runs.append((text.length, range, true))
                text.append("\u{FFFC}")
            }
            next = NSMaxRange(clipped)
        }
        copyText(until: NSMaxRange(side))
        guard var word = wordBoundary(in: text, forward: forward) else { return nil }
        // The word selection stops at a change of formatting. Deleting from
        // the same position must not also remove a neighboring link or word,
        // even in prose with no space between them.
        func joinsWords(at index: Int) -> Bool {
            index > 0 && index < text.length
                && !MarkdownInlineBoundaries.isSeparator(text.character(at: index - 1))
                && !MarkdownInlineBoundaries.isSeparator(text.character(at: index))
        }
        if forward {
            if let next = runs.first(where: { $0.start < word && joinsWords(at: $0.start) }) {
                word = next.start
            }
        } else if let previous = runs.last(where: { $0.start > word && joinsWords(at: $0.start) }) {
            word = previous.start
        }
        let unit = forward ? word - 1 : word
        guard unit < text.length, let run = runs.last(where: { $0.start <= unit }) else { return nil }
        let edge = run.attachment
            ? (forward ? NSMaxRange(run.source) : run.source.location)
            : run.source.location + word - run.start
        return NSRange(location: min(edge, caret), length: abs(edge - caret))
    }

    private func wordBoundary(in text: NSString, forward: Bool) -> Int? {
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
        return word
    }
}
