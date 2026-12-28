import EditorKit
import SwiftUI
import UIKit

extension EditorViewController {
    func presentLinkEditor(for link: MarkdownExistingLink) {
        presentLinkForm { finish in
            LinkEditorView(
                link: link,
                onSave: { [weak self] address in
                    finish { self?.controller.updateLink(link, destination: address) }
                },
                onRemove: { [weak self] in finish { self?.controller.updateLink(link, destination: nil) } },
                onCancel: { finish {} }
            )
        }
    }

    func presentNewLinkForm(for link: MarkdownNewLink) {
        presentLinkForm { finish in
            NewLinkView(
                link: link,
                onAdd: { [weak self] link in finish { self?.controller.insertLink(link) } },
                onCancel: { finish {} }
            )
        }
    }

    /// Editing resumes after the sheet closes, with the caret still in its place.
    private func presentLinkForm(_ form: (_ finish: @escaping (@escaping () -> Void) -> Void) -> some View) {
        guard presentedViewController == nil else { return }
        let content = form { [weak self] change in
            guard let self else { return }
            dismiss(animated: true) { [weak self] in
                change()
                self?.controller.textView.becomeFirstResponder()
            }
        }
        let host = UIHostingController(rootView: content)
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
