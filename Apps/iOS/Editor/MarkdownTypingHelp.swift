import UIKit

/// What the system keyboard may do with the text a person types: capitalize
/// sentences, mark misspelled words, suggest words and correct them.
enum MarkdownTypingHelp: Equatable {
    /// Code, math, addresses and other text that has to stay as typed.
    case none
    /// `startsText` is true behind the marker of a list item, a heading or a
    /// quote, where the keyboard does not see that a sentence starts. It holds
    /// for the whole first word, so that nothing changes in the middle of it.
    case prose(correctsSpelling: Bool, startsText: Bool = false)

    /// What to type instead of `text`, where the keyboard would do something on
    /// its own that no trait turns off.
    static func replacement(
        for text: String, in range: NSRange, of source: NSString, isProse: Bool, curlsApostrophes: Bool
    ) -> String? {
        guard NSMaxRange(range) <= source.length else { return nil }
        guard isProse else {
            // The keyboard makes a period of two spaces unless the app types the second one.
            let followsSpace = range.location > 0 && source.character(at: range.location - 1) == 0x20
            return text == " " && range.length == 0 && followsSpace ? text : nil
        }
        // A corrected contraction arrives with a straight apostrophe.
        guard curlsApostrophes, range.length > 0, text.count > 1, text.contains("'"),
              text.allSatisfy({ $0.isLetter || $0 == "'" }) else { return nil }
        return text.replacingOccurrences(of: "'", with: "’")
    }
}

extension UITextView {
    var typingHelp: MarkdownTypingHelp {
        get {
            autocapitalizationType == .none
                ? .none
                : .prose(
                    correctsSpelling: autocorrectionType != .no, startsText: autocapitalizationType == .words
                )
        }
        set {
            guard case .prose(let corrects, let startsText) = newValue else {
                autocapitalizationType = .none
                autocorrectionType = .no
                // Without correction, the default marks nothing. With `.no`, the
                // keyboard takes its row of suggestions away as well, and
                // everything above it jumps.
                spellCheckingType = .default
                return
            }
            spellCheckingType = .yes
            autocapitalizationType = startsText ? .words : .sentences
            // The default follows the Auto-Correction switch in the system's keyboard settings.
            autocorrectionType = corrects ? .default : .no
        }
    }
}

/// Follows the caret of one text view and tells the keyboard when it crosses
/// into or out of literal text.
///
/// The keyboard reads these traits only when it is told to load them again.
/// Doing that inside a keystroke, or while an input method composes a word,
/// would cut the input off, so a change waits until the event is over and the
/// composition or the dictation has ended.
@MainActor
final class MarkdownTypingHelpCoordinator {
    private weak var textView: UITextView?
    private let helpAtCaret: () -> MarkdownTypingHelp
    private var isScheduled = false

    init(textView: UITextView, helpAtCaret: @escaping () -> MarkdownTypingHelp) {
        self.textView = textView
        self.helpAtCaret = helpAtCaret
    }

    /// Call after every change of the text or the selection. Cheap while nothing changes.
    func caretDidMove() {
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.isScheduled = false
            self?.update()
        }
    }

    /// Sets the traits at once. Used before the keyboard appears.
    func update() {
        guard let textView, textView.markedTextRange == nil,
              // Loading the keyboard again would end the dictation.
              textView.textInputMode?.primaryLanguage != "dictation" else { return }
        let help = helpAtCaret()
        guard help != textView.typingHelp else { return }
        textView.typingHelp = help
        guard textView.isFirstResponder else { return }
        textView.reloadInputViews()
        // The Shift key follows the caret, not the traits.
        textView.inputDelegate?.selectionWillChange(textView)
        textView.inputDelegate?.selectionDidChange(textView)
    }
}
