import UIKit

/// Builds the format-shortcut bar shown above the keyboard while editing, wiring
/// each button to a `MarkdownEditorController` formatting command (which routes
/// through the shared EditorKit edit-plan computers). A scrollable toolbar keeps
/// every action reachable on a narrow iPhone while staying a single row on iPad.
/// Every action that synchronously commits an edit (formatting, undo/redo) fires
/// `Haptics.created()`, matching the same tap-confirmation tick used for the
/// checkbox toggle and file-management actions; "Insert Image" is excluded since
/// it only opens a picker sheet and has not yet made any edit.
extension MarkdownEditorController {
    func makeKeyboardToolbar() -> MarkdownEditorAccessoryView {
        typealias Action = MarkdownEditorAccessoryView.Action
        func action(_ symbol: String, _ label: String, key: String? = nil, _ handler: @escaping () -> Void) -> Action {
            Action(symbol: symbol, accessibilityLabel: label, key: key, handler: handler)
        }

        let groups: [[Action]] = [
            [
                action("arrow.uturn.backward", NSLocalizedString("Undo", comment: "")) { [weak self] in
                    self?.textView.undoManager?.undo()
                    self?.applyRendering(preservingSelection: true)
                    Haptics.created()
                },
                action("arrow.uturn.forward", NSLocalizedString("Redo", comment: "")) { [weak self] in
                    self?.textView.undoManager?.redo()
                    self?.applyRendering(preservingSelection: true)
                    Haptics.created()
                }
            ],
            [action("number", NSLocalizedString("Heading", comment: ""), key: "heading") { [weak self] in
                self?.cycleHeading(); Haptics.created()
            }],
            [
                action("bold", NSLocalizedString("Bold", comment: ""), key: "bold") { [weak self] in
                    self?.toggleInlineStyle(.strong); Haptics.created()
                },
                action("italic", NSLocalizedString("Italic", comment: ""), key: "italic") { [weak self] in
                    self?.toggleInlineStyle(.emphasis); Haptics.created()
                },
                action(
                    "chevron.left.forwardslash.chevron.right",
                    NSLocalizedString("Code", comment: ""),
                    key: "code"
                ) { [weak self] in self?.toggleInlineStyle(.code); Haptics.created() },
                action("strikethrough", NSLocalizedString("Strikethrough", comment: ""), key: "strike") { [weak self] in
                    self?.toggleInlineStyle(.strikethrough); Haptics.created()
                }
            ],
            [
                action("list.bullet", NSLocalizedString("Bulleted List", comment: ""), key: "bullet") { [weak self] in
                    self?.toggleBulletList(); Haptics.created()
                },
                action("list.number", NSLocalizedString("Numbered List", comment: ""), key: "numbered") { [weak self] in
                    self?.toggleNumberedList(); Haptics.created()
                },
                action("checklist", NSLocalizedString("Task List", comment: ""), key: "task") { [weak self] in
                    self?.toggleTaskList(); Haptics.created()
                },
                action("text.quote", NSLocalizedString("Quote", comment: ""), key: "quote") { [weak self] in
                    self?.toggleBlockquote(); Haptics.created()
                }
            ],
            [
                action("curlybraces", NSLocalizedString("Code Block", comment: ""), key: "codeblock") { [weak self] in
                    self?.insertCodeBlock(); Haptics.created()
                },
                action("function", NSLocalizedString("Math Block", comment: ""), key: "mathblock") { [weak self] in
                    self?.insertMathBlock(); Haptics.created()
                }
            ],
            [
                action("link", NSLocalizedString("Link", comment: ""), key: "link") { [weak self] in
                    self?.wrapInLink(); Haptics.created()
                },
                action("photo", NSLocalizedString("Insert Image", comment: ""), key: "image") { [weak self] in
                    self?.onRequestImageInsertion?()
                }
            ]
        ]

        return MarkdownEditorAccessoryView(groups: groups) { [weak self] in
            self?.textView.resignFirstResponder()
        }
    }
}
