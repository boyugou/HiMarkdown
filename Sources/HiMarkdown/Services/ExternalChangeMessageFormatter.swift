import Foundation

enum ExternalChangeMessageFormatter {
    static func message(for document: MarkdownDocument) -> String {
        message(for: document, warning: nil)
    }

    static func message(for document: MarkdownDocument, warning: ExternalChangeWarning?) -> String {
        if warning?.fingerprint.exists == false {
            return deletedFileMessage(for: document)
        }

        if document.isDirty {
            return String(
                format: L(
                    "%@ changed on disk while you also have unsaved edits. Hi Markdown will not overwrite either version automatically. Use Save As to keep your local edits, or choose Revert to Saved if you want to discard them and reload the disk version."
                ),
                document.displayName
            )
        }

        return String(
            format: L("%@ changed on disk since you opened it. Choose Revert to Saved to reload the disk version."),
            document.displayName
        )
    }

    private static func deletedFileMessage(for document: MarkdownDocument) -> String {
        if document.isDirty {
            return String(
                format: L(
                    "%@ was deleted on disk while you also have unsaved edits. Hi Markdown will not recreate or overwrite that path automatically. Use Save As to keep your local edits in a new Markdown file, or choose Revert to Saved to discard them."
                ),
                document.displayName
            )
        }

        return String(
            format: L(
                "%@ was deleted on disk since you opened it. Hi Markdown will not recreate that path automatically. Choose Revert to Saved to close the missing disk version, or use Save As if you want to keep a new copy."
            ),
            document.displayName
        )
    }
}
