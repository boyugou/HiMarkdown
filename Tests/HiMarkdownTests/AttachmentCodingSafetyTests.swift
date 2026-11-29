import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AttachmentCodingSafetyTests: XCTestCase {
    /// The editor's `NSTextAttachment` subclasses are used as image factories,
    /// but TextKit can still archive/unarchive a text storage that contains them
    /// (copy, drag, state restoration), so their `required init?(coder:)` must
    /// decode without trapping. Exercise the real coder path with an
    /// archive/unarchive round-trip rather than scanning source for `fatalError`.
    @MainActor
    func testEditorAttachmentsDecodeThroughCoderWithoutTrapping() throws {
        let attachments: [NSTextAttachment] = [
            MarkdownInlineMathAttachment(latex: "x^2", pointSize: 14, color: .labelColor),
            MarkdownEmojiAttachment(emoji: "😀", pointSize: 14),
            MarkdownAlertIconAttachment(kind: .note, color: .labelColor, pointSize: 14),
        ]

        for attachment in attachments {
            let data = try NSKeyedArchiver.archivedData(withRootObject: attachment, requiringSecureCoding: false)
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
            unarchiver.requiresSecureCoding = false
            let decoded = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
            unarchiver.finishDecoding()

            XCTAssertNotNil(decoded, "\(type(of: attachment)) init?(coder:) returned nil")
            XCTAssertTrue(decoded is NSTextAttachment, "\(type(of: attachment)) did not decode to an NSTextAttachment")
        }
    }
}
