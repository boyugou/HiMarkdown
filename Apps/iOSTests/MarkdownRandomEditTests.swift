import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Random caret moves and edits. After every step the editor, which renders only what changed,
/// must be styled like the same document opened again. A failure prints its chain seed.
/// `RandomEditChain.requested` lists the environment variables that replay one chain or run
/// many; `xcodebuild` passes a variable on when its name starts with TEST_RUNNER_.
@MainActor
final class MarkdownRandomEditTests: XCTestCase {
    func testRandomChainsMatchOpenedDocuments() {
        let (seeds, steps) = RandomEditChain.requested(count: 6, steps: 12)
        for style in RandomEditChain.Style.allCases {
            for seed in seeds {
                if let failure = runChain(seed: seed, style: style, steps: steps) { XCTFail(failure) }
            }
        }
    }

    private func editor(_ source: String) -> MarkdownEditorController {
        let editor = MarkdownEditorController()
        editor.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        editor.textView.layoutIfNeeded()
        editor.replaceSource(source)
        // Without the keyboard, the text shows no caret and reveals no markup.
        editor.textViewDidBeginEditing(editor.textView)
        return editor
    }

    private func runChain(seed: UInt64, style: RandomEditChain.Style, steps: Int) -> String? {
        var chain = RandomEditChain(seed: seed, style: style)
        let live = editor(chain.document())
        let view = live.textView
        live.applyRendering(preservingSelection: true)

        for number in 0..<steps {
            guard let step = chain.step(in: view.textStorage.string as NSString) else { continue }
            let before = view.textStorage.string
            switch step {
            case let .select(range):
                view.selectedRange = range
            case let .replace(range, text, _):
                view.selectedRange = range
                if live.textView(view, shouldChangeTextIn: range, replacementText: text) {
                    if text.isEmpty { view.deleteBackward() } else { view.insertText(text) }
                }
            }
            if chain.continuesAtOnce(), number < steps - 1 { continue }
            live.applyRendering(preservingSelection: true)

            if let index = RenderFingerprint.splitCharacter(in: view.textStorage) {
                return "\(style) chain seed \(seed) step \(number) (\(step)) splits a character at \(index)"
            }
            let opened = editor(view.textStorage.string)
            opened.textView.selectedRange = view.selectedRange
            opened.applyRendering(preservingSelection: true)
            guard let difference = RenderFingerprint.firstDivergence(view.textStorage, opened.textView.textStorage)
            else { continue }
            let source = view.textStorage.string as NSString
            let start = max(0, difference.index - 24)
            let near = source.substring(with: NSRange(location: start, length: min(72, source.length - start)))
            return """
            \(style) chain seed \(seed) step \(number) (\(step)) differs at \(difference.index) near \(near.debugDescription)
              edited: \(difference.live)
              opened: \(difference.full)
              selection: \(view.selectedRange)
            BEFORE: \(before.debugDescription)
            """
        }
        return nil
    }
}
