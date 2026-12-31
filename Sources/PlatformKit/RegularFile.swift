import Darwin
import Foundation

public extension Data {
    /// Reads one regular file. Even a recent document can have been replaced
    /// by a named pipe. Opening a pipe for reading normally waits for a writer,
    /// so check the descriptor we actually opened, with blocking disabled.
    init(regularFileAt url: URL, maxBytes: Int = .max) throws {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let failure = errno
            let code: CocoaError.Code = switch failure {
            case ENOENT, ENOTDIR: .fileReadNoSuchFile
            case EACCES, EPERM: .fileReadNoPermission
            default: .fileReadUnknown
            }
            throw CocoaError(code, userInfo: [
                NSFilePathErrorKey: url.path,
                NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(failure))
            ])
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0 else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        guard info.st_size <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
        // In particular, never hand a prefix to the editor as if it were
        // the entire file when a read was short or the file grew underneath it.
        let expected = Int(info.st_size)
        let modified = info.st_mtimespec
        var bytes = Data()
        while bytes.count < expected {
            let request = Swift.min(expected - bytes.count, 1_048_576)
            guard let chunk = try handle.read(upToCount: request), !chunk.isEmpty else {
                throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
            if bytes.isEmpty { bytes = chunk } else { bytes.append(chunk) }
        }
        guard fstat(descriptor, &info) == 0, info.st_size == expected,
              info.st_mtimespec.tv_sec == modified.tv_sec, info.st_mtimespec.tv_nsec == modified.tv_nsec else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        self = bytes
    }
}

public extension URL {
    /// File coordination can open a pipe before calling the accessor. Check
    /// the path after acquiring access, then still validate the opened file.
    /// An absent item may be a cloud placeholder or a destination for Save As.
    var isKnownNonregularFile: Bool {
        var info = stat()
        return isFileURL && stat(path, &info) == 0 && info.st_mode & S_IFMT != S_IFREG
    }
}
