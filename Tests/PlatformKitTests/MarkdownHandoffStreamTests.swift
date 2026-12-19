import XCTest
@testable import PlatformKit

final class MarkdownHandoffStreamTests: XCTestCase {
    func testSendClosesEmptyStreamAndWritesOnlyTheSelectedSlice() {
        let bytes = Data([1, 2, 3, 4, 5])
        for payload in [Data(), bytes[1..<4]] {
            let output = OutputStream.toMemory()
            MarkdownHandoffStream.send(payload, over: output)
            XCTAssertEqual(output.streamStatus, .closed)
            XCTAssertEqual(output.property(forKey: .dataWrittenToMemoryStreamKey) as? Data, payload)
        }
    }

    /// A bound stream pair stands in for the continuation streams the system
    /// hands the two devices: bytes written to `output` arrive on `input`.
    func testSendReceiveRoundTripsAcrossBoundStreams() throws {
        var input: InputStream?
        var output: OutputStream?
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &input, outputStream: &output)
        let inStream = try XCTUnwrap(input)
        let outStream = try XCTUnwrap(output)

        let payload = MarkdownHandoffPayload(
            fileName: "Big Note.md",
            contents: String(repeating: "Quick brown fox 🦊.\n", count: 2000)
        )
        let encoded = payload.encoded()

        let done = expectation(description: "received")
        var received = Data()
        DispatchQueue.global().async {
            received = MarkdownHandoffStream.receiveAll(from: inStream)
            done.fulfill()
        }
        DispatchQueue.global().async {
            MarkdownHandoffStream.send(encoded, over: outStream)
        }

        wait(for: [done], timeout: 10)
        XCTAssertEqual(received, encoded)
        XCTAssertEqual(MarkdownHandoffPayload.decode(received), payload)
    }
}
