import EditorKit
import SwiftUI
import UIKit

extension EditorViewController {
    func presentLinkEditor(for link: MarkdownExistingLink) {
        guard presentedViewController == nil else { return }
        // Editing resumes after the sheet closes, with the caret still in the link.
        let finish: (@escaping () -> Void) -> Void = { [weak self] change in
            guard let self else { return }
            dismiss(animated: true) { [weak self] in
                change()
                self?.controller.textView.becomeFirstResponder()
            }
        }
        let editor = LinkEditorView(
            link: link,
            onSave: { [weak self] address in
                finish { self?.controller.updateLink(link, destination: address) }
            },
            onRemove: { [weak self] in finish { self?.controller.updateLink(link, destination: nil) } },
            onCancel: { finish {} }
        )
        let host = UIHostingController(rootView: editor)
        host.modalPresentationStyle = .formSheet
        host.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        // A form sheet on iPad is a small window of its own.
        host.preferredContentSize = CGSize(width: 480, height: 280)
        if traitCollection.horizontalSizeClass == .compact, let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }
}
