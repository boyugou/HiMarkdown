import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class TextEncodingTests: XCTestCase {
    func testRefusesPartialUTF16CodeUnitsAndKeepsContentAfterUTF8Signature() throws {
        for bytes: [UInt8] in [[0xff, 0xfe, 0x41, 0, 0x42], [0xfe, 0xff, 0, 0x41, 0x42]] {
            XCTAssertThrowsError(try TextEncoding.decode(Data(bytes)))
        }
        let bom = Data([0xef, 0xbb, 0xbf])
        let original = bom + bom + Data("Café".utf8)
        let decoded = try TextEncoding.decode(original)
        XCTAssertEqual(try decoded.encoding.encodedData(for: decoded.text), original)
    }

    func testDecodesPlainUTF8Data() throws {
        let decoded = try TextEncoding.decode(Data("# Title\n".utf8))

        XCTAssertEqual(decoded.text, "# Title\n")
        XCTAssertEqual(decoded.encoding, .utf8)
    }

    func testDecodesUTF8BOMDataWithoutKeepingBOMInText() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data("# Title\n".utf8))

        let decoded = try TextEncoding.decode(data)

        XCTAssertEqual(decoded.text, "# Title\n")
        XCTAssertEqual(decoded.encoding, .utf8BOM)
    }

    func testEncodesUTF8BOMData() throws {
        let data = try TextEncoding.utf8BOM.encodedData(for: "# Title\n")

        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(data: data.dropFirst(3), encoding: .utf8), "# Title\n")
    }

    func testUTF16LERoundTripPreservesEncoding() throws {
        let original = "# 标题\nbody"
        let data = try TextEncoding.utf16LE.encodedData(for: original)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xFE])

        let decoded = try TextEncoding.decode(data)
        XCTAssertEqual(decoded.text, original)
        XCTAssertEqual(decoded.encoding, .utf16LE)
    }

    func testUTF16BERoundTripPreservesEncoding() throws {
        let original = "# 标题\nbody"
        let data = try TextEncoding.utf16BE.encodedData(for: original)
        XCTAssertEqual(Array(data.prefix(2)), [0xFE, 0xFF])

        let decoded = try TextEncoding.decode(data)
        XCTAssertEqual(decoded.text, original)
        XCTAssertEqual(decoded.encoding, .utf16BE)
    }

    func testUnsupportedTextEncodingHasUserFacingErrorDescription() {
        // Invalid UTF-8 with no recognized BOM.
        let data = Data([0x80, 0x81, 0xFE])

        XCTAssertThrowsError(try TextEncoding.decode(data)) { error in
            XCTAssertEqual(error as? TextEncoding.DecodeError, .unsupportedEncoding)
            XCTAssertNotNil((error as? LocalizedError)?.errorDescription)
        }
    }

    // MARK: End-to-end byte-fidelity round trips

    /// `decode` then `encodedData` must reproduce the original on-disk bytes for
    /// each encoding, including CRLF endings (which the document layer reapplies).
    /// These build the input from RAW bytes — not via `encodedData` — so the
    /// decode path is exercised independently of the encode path.
    func testByteIdentityRoundTripFromRawBytes() throws {
        let cases: [(name: String, bytes: [UInt8])] = [
            ("utf8 + LF", Array("# Title\nbody\n".utf8)),
            ("utf8 BOM + CRLF", [0xEF, 0xBB, 0xBF] + Array("# T\r\nb\r\n".utf8)),
            ("utf16LE BOM + CRLF", [0xFF, 0xFE] + Array(try XCTUnwrap("# 标题\r\nb".data(using: .utf16LittleEndian)))),
            ("utf16BE BOM + CRLF", [0xFE, 0xFF] + Array(try XCTUnwrap("# 标题\r\nb".data(using: .utf16BigEndian)))),
        ]
        for (name, bytes) in cases {
            let original = Data(bytes)
            let decoded = try TextEncoding.decode(original)
            let reencoded = try decoded.encoding.encodedData(for: decoded.text)
            XCTAssertEqual(reencoded, original, "no-edit round trip changed the bytes for \(name)")
        }
    }

    func testUTF32LEBOMIsNotMisreadAsUTF16() {
        // `FF FE 00 00` is the UTF-32 LE BOM; it must not be decoded as UTF-16 LE
        // with a leading NUL. Hi Markdown does not support UTF-32, so it is
        // rejected with the user-facing error rather than silently mis-decoded.
        let data = Data([0xFF, 0xFE, 0x00, 0x00] + Array("body".utf8))
        XCTAssertThrowsError(try TextEncoding.decode(data)) { error in
            XCTAssertEqual(error as? TextEncoding.DecodeError, .unsupportedEncoding)
        }
    }

    func testExplicitEndianDecodePreservesABodyBOM() throws {
        // A genuine U+FEFF (ZWNBSP) in the body, after the file's own BOM, must
        // survive: decoding with an explicit-endian encoding (not the generic
        // `.utf16`, which would also eat the body BOM) keeps it.
        let body = try XCTUnwrap("\u{FEFF}A".data(using: .utf16LittleEndian))
        let decoded = try TextEncoding.decode(Data([0xFF, 0xFE]) + body)
        XCTAssertEqual(decoded.text, "\u{FEFF}A")
        XCTAssertEqual(decoded.encoding, .utf16LE)
    }
}
