import EditorKit
import MarkdownCore
import UIKit

/// A command of the bar above the keyboard, the style panel and the iPad
/// shortcut bar, with the same name and symbol in each of them.
enum EditingAction: Hashable {
    // What the line is.
    case heading(Int), body, quote, codeStyle
    case bulletedList, numberedList, taskList, outdent, indent
    // How the words look.
    case bold, italic, underline, strikethrough, highlight, code
    // What to add at the caret.
    case image, table, link, noteLink, codeBlock, math, footnote, callout(MarkdownBlock.AlertKind), divider
    case undo, redo

    static let textStyles: [EditingAction] = [.heading(1), .heading(2), .heading(3), .body]
    static let inlineStyles: [EditingAction] = [.bold, .italic, .underline, .strikethrough, .highlight, .code]
    static let blockStyles: [EditingAction] = [.quote, .codeStyle]
    static let lists: [EditingAction] = [.taskList, .bulletedList, .numberedList]

    var title: String {
        switch self {
        case .heading(1): NSLocalizedString("Title", comment: "")
        case .heading(2): NSLocalizedString("Heading", comment: "")
        case .heading(3): NSLocalizedString("Subheading", comment: "")
        case .heading(let level): String(format: NSLocalizedString("Heading %d", comment: ""), level)
        case .body: NSLocalizedString("Body", comment: "")
        case .quote: NSLocalizedString("Quote", comment: "")
        case .codeStyle, .codeBlock: NSLocalizedString("Code Block", comment: "")
        case .bulletedList: NSLocalizedString("Bulleted List", comment: "")
        case .numberedList: NSLocalizedString("Numbered List", comment: "")
        case .taskList: NSLocalizedString("Task List", comment: "")
        case .outdent: NSLocalizedString("Decrease Indent", comment: "")
        case .indent: NSLocalizedString("Increase Indent", comment: "")
        case .bold: NSLocalizedString("Bold", comment: "")
        case .italic: NSLocalizedString("Italic", comment: "")
        case .underline: NSLocalizedString("Underline", comment: "")
        case .strikethrough: NSLocalizedString("Strikethrough", comment: "")
        case .highlight: NSLocalizedString("Highlight", comment: "")
        case .code: NSLocalizedString("Code", comment: "")
        case .image: NSLocalizedString("Image", comment: "")
        case .table: NSLocalizedString("Table", comment: "")
        case .link: NSLocalizedString("Link", comment: "")
        case .noteLink: NSLocalizedString("Link to Document", comment: "")
        case .math: NSLocalizedString("Math", comment: "")
        case .footnote: NSLocalizedString("Footnote", comment: "")
        case .callout(.note): NSLocalizedString("Note", comment: "")
        case .callout(.tip): NSLocalizedString("Tip", comment: "")
        case .callout(.important): NSLocalizedString("Important", comment: "")
        case .callout(.warning): NSLocalizedString("Warning", comment: "")
        case .callout(.caution): NSLocalizedString("Caution", comment: "")
        case .divider: NSLocalizedString("Divider", comment: "")
        case .undo: NSLocalizedString("Undo", comment: "")
        case .redo: NSLocalizedString("Redo", comment: "")
        }
    }

    var symbol: String {
        switch self {
        case .heading, .body: "textformat"
        case .quote: "text.quote"
        case .codeStyle, .codeBlock: "curlybraces.square"
        case .bulletedList: "list.bullet"
        case .numberedList: "list.number"
        case .taskList: "checklist"
        case .outdent: "decrease.indent"
        case .indent: "increase.indent"
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .strikethrough: "strikethrough"
        case .highlight: "highlighter"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .image: "photo"
        case .table: "tablecells"
        case .link: "link"
        case .noteLink: "doc.text"
        case .math: "function"
        case .footnote: "textformat.superscript"
        case .callout(.note): "info.circle"
        case .callout(.tip): "lightbulb"
        case .callout(.important): "exclamationmark.bubble"
        case .callout(.warning): "exclamationmark.triangle"
        case .callout(.caution): "exclamationmark.octagon"
        case .divider: "minus"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        }
    }

    var inlineStyle: MarkdownInlineStyle? {
        switch self {
        case .bold: .strong
        case .italic: .emphasis
        case .code: .code
        case .strikethrough: .strikethrough
        case .highlight: .highlight
        default: nil
        }
    }

    init?(_ style: MarkdownInlineStyle) {
        switch style {
        case .strong: self = .bold
        case .emphasis: self = .italic
        case .code: self = .code
        case .strikethrough: self = .strikethrough
        case .highlight: self = .highlight
        case .inlineMath: return nil
        }
    }

    /// What has to be possible at the caret. Nil when the command works everywhere.
    fileprivate var formatCommand: MarkdownFormatCommand? {
        switch self {
        case .heading: .heading
        case .quote, .callout: .quote
        case .bulletedList, .numberedList, .taskList: .list
        case .bold: .bold
        case .italic: .italic
        case .underline: .underline
        case .strikethrough: .strikethrough
        case .highlight: .highlight
        case .code: .inlineCode
        case .image: .image
        case .table: .table
        case .link, .noteLink: .link
        case .codeBlock: .codeBlock
        case .math: .mathBlock
        case .footnote: .footnote
        case .divider: .thematicBreak
        // Both also take a code block apart again.
        case .body, .codeStyle, .outdent, .indent, .undo, .redo: nil
        }
    }
}

/// What the text at the caret is and what can be done with it.
struct EditingState: Equatable {
    var headingLevel = 0
    var isQuote = false
    var isCodeBlock = false
    var list: EditingAction?
    var inlineStyles: Set<EditingAction> = []
    var availability: MarkdownFormatAvailability?
    var canUndo = false
    var canRedo = false

    /// The styles whose span contains the caret, also nested ones, so a caret
    /// inside `**bold _and italic_**` marks both.
    static func styles(at caret: Int, in spans: [MarkdownSpan]) -> Set<EditingAction> {
        var styles: Set<EditingAction> = []
        for span in spans where NSLocationInRange(caret, span.sourceRange) {
            switch span.kind {
            case .strong: styles.insert(.bold)
            case .emphasis: styles.insert(.italic)
            case .strongEmphasis: styles.formUnion([.bold, .italic])
            case .code: styles.insert(.code)
            case .strikethrough: styles.insert(.strikethrough)
            case .highlight: styles.insert(.highlight)
            case .htmlUnderline: styles.insert(.underline)
            default: break
            }
        }
        return styles
    }

    func isActive(_ action: EditingAction) -> Bool {
        switch action {
        case .heading(let level): level == headingLevel
        case .body: headingLevel == 0 && !isQuote && !isCodeBlock && list == nil && availability?.isProse == true
        case .quote: isQuote
        case .codeStyle: isCodeBlock
        default: action == list || inlineStyles.contains(action)
        }
    }

    func allows(_ action: EditingAction) -> Bool {
        switch action {
        case .undo: canUndo
        case .redo: canRedo
        case .outdent, .indent: list != nil
        case .body, .codeStyle: isCodeBlock || availability?.isProse == true
        default: action.formatCommand.map { availability?.allows($0) == true } ?? true
        }
    }

    /// The name of the style at the caret, for people who cannot see it.
    var styleName: String {
        let style: EditingAction = isCodeBlock
            ? .codeStyle
            : headingLevel > 0
                ? .heading(headingLevel)
                : list ?? (isQuote ? .quote : .body)
        return style.title
    }
}
