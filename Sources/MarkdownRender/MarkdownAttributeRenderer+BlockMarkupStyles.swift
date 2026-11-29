import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    func styleBlockMarkup(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        let visibility = visibilityPolicy.visibility(for: block)
        styleMarkup(in: attributed, range: block.markupRange, visibility: visibility)
        styleMarkup(in: attributed, range: block.trailingMarkupRange, visibility: visibility)
    }

    /// Like `styleBlockMarkup` but consults `markupVisibility` instead of
    /// caret-driven `visibility`, so frozen-render constructs (heading, task
    /// list) keep their markup hidden even when the caret is on the line.
    func styleFrozenBlockMarkup(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        let visibility = visibilityPolicy.markupVisibility(for: block)
        styleMarkup(in: attributed, range: block.markupRange, visibility: visibility)
        styleMarkup(in: attributed, range: block.trailingMarkupRange, visibility: visibility)
        markFrozenLeadingBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
    }

    /// Tags a permanently-concealed LEADING marker run with
    /// `.hiMarkdownFrozenBlockMarkup` so the text view keeps a resting caret
    /// out of it (see the key's doc). Only applies when the block's markup
    /// truly never reveals (`frozenMarkup` class — i.e. the user has not opted
    /// into revealing simple block markup on focus) and the markup precedes
    /// the content: a setext heading's underline sits BELOW the content, where
    /// "snap to the run's end" would park the caret at the underline's tail
    /// instead of anywhere useful.
    private func markFrozenLeadingBlockMarkup(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        guard visibilityPolicy.markupRevealClass(for: block) == .frozenMarkup,
              let markupRange = block.markupRange,
              markupRange.location != NSNotFound,
              markupRange.length > 0,
              markupRange.location <= block.contentRange.location,
              NSMaxRange(markupRange) <= attributed.length else {
            return
        }
        attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: markupRange)
    }

    func styleReadableBlockMarkup(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        let visibility = visibilityPolicy.visibility(for: block)
        switch visibility {
        case .revealed:
            styleMarkup(in: attributed, range: block.markupRange, visibility: visibility)
        case .concealed:
            styleSubtleSourceMarkup(in: attributed, range: block.markupRange)
        }
        styleMarkup(in: attributed, range: block.trailingMarkupRange, visibility: visibility)
    }
}
