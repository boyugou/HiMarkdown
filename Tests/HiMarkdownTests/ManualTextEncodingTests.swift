import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ManualTextEncodingTests: XCTestCase {
    func testDecodesWindowsLatin1BytesUTF8CannotRead() {
        // 0x92 is a curly apostrophe in Windows-1252; it is not valid UTF-8.
        let data = Data([0x49, 0x74, 0x92, 0x73]) // "It’s"
        XCTAssertNil(String(data: data, encoding: .utf8), "precondition: not valid UTF-8")
        XCTAssertEqual(ManualTextEncoding.windowsLatin1.decode(data), "It\u{2019}s")
    }

    func testRoundTripGB18030() {
        let original = "你好，世界"
        let data = original.data(using: ManualTextEncoding.gb18030.stringEncoding)!
        XCTAssertNotEqual(data, Data(original.utf8))
        XCTAssertEqual(ManualTextEncoding.gb18030.decode(data), original)
    }

    func testRoundTripShiftJIS() {
        let original = "こんにちは"
        let data = original.data(using: ManualTextEncoding.shiftJIS.stringEncoding)!
        XCTAssertEqual(ManualTextEncoding.shiftJIS.decode(data), original)
    }

    func testRoundTripBig5() {
        let original = "繁體中文"
        let data = original.data(using: ManualTextEncoding.big5.stringEncoding)!
        XCTAssertEqual(ManualTextEncoding.big5.decode(data), original)
    }

    func testEveryEncodingHasAResolvableStringEncoding() {
        for encoding in ManualTextEncoding.allCases {
            // A round-trip of plain ASCII must work in every supported encoding.
            let data = "abc 123".data(using: encoding.stringEncoding)
            XCTAssertNotNil(data, "\(encoding) should encode ASCII")
            XCTAssertEqual(encoding.decode(data!), "abc 123")
        }
    }

    func testDisplayNamesAreUnique() {
        let names = ManualTextEncoding.allCases.map(\.displayName)
        XCTAssertEqual(names.count, Set(names).count)
    }
}
