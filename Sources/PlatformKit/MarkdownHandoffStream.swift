import Foundation

/// Moves a non-Sendable stream onto the background pump under Swift 6
/// concurrency. Safe: only the single pump call touches the boxed stream.
public struct HandoffStreamBox<Stream>: @unchecked Sendable {
    public let stream: Stream
    public init(stream: Stream) { self.stream = stream }
}

/// Pumps a document across an `NSUserActivity` continuation stream pair. The
/// transfer is one-way: the device that owns the open document writes the
/// encoded `MarkdownHandoffPayload` to its output stream and closes it; the
/// continuing device reads to end-of-stream and decodes. Both calls block and
/// poll for stream readiness, so run them off the main thread.
public enum MarkdownHandoffStream {
    /// Writes `data` to a continuation output stream and closes it.
    public static func send(_ data: Data, over output: OutputStream) {
        output.open()
        defer { output.close() }
        data.withUnsafeBytes { raw in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                guard output.hasSpaceAvailable else {
                    if isFinished(output.streamStatus) { return }
                    usleep(2_000)
                    continue
                }
                let written = output.write(bytes.advanced(by: offset), maxLength: raw.count - offset)
                guard written > 0 else { return }
                offset += written
            }
        }
    }

    /// Reads a continuation input stream to end and returns the accumulated bytes.
    public static func receiveAll(from input: InputStream) -> Data {
        input.open()
        defer { input.close() }
        var data = Data()
        let capacity = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: capacity)
        while true {
            guard input.hasBytesAvailable else {
                if isFinished(input.streamStatus) { return data }
                usleep(2_000)
                continue
            }
            let read = input.read(&buffer, maxLength: capacity)
            if read <= 0 { return data }  // 0 = end, negative = error
            data.append(buffer, count: read)
        }
    }

    private static func isFinished(_ status: Stream.Status) -> Bool {
        switch status {
        case .atEnd, .closed, .error, .notOpen: return true
        default: return false
        }
    }
}
