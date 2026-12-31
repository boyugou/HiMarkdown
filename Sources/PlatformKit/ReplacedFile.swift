import Foundation

public extension Data {
    /// Replaces the contents of a file at once, so that a crash leaves the old or the
    /// new ones. The system puts a new file in its place for that. The new file gets the
    /// creation date, the tags and everything else that people and other apps have
    /// attached to the old one.
    func replaceContents(ofFileAt url: URL) throws {
        // The old file stays readable through this until it is closed.
        let old = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        defer { if old >= 0 { close(old) } }
        // A save must not wait for another process at a named pipe or
        // replace a special file. A regular file can be write-only.
        var information = stat()
        if old >= 0 || errno != ENOENT {
            let status = old >= 0 ? fstat(old, &information) : lstat(url.path, &information)
            guard status == 0, information.st_mode & S_IFMT == S_IFREG else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
        }
        try write(to: url, options: .atomic)
        guard old >= 0 else { return }
        // The contents are what counts, so nothing here may fail the save.
        let new = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard new >= 0 else { return }
        defer { close(new) }
        _ = fcopyfile(old, new, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL))
        removeWhatDescribesOldContents(from: new)
        let time = information.st_birthtimespec
        let created = Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
        try? FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: url.path)
    }
}

/// Such as a checksum. The system knows by the name what a save must not keep, but
/// counts what the Finder shows and the name of the encoding as well.
private func removeWhatDescribesOldContents(from file: Int32) {
    let kept = [XATTR_FINDERINFO_NAME, XATTR_RESOURCEFORK_NAME, "com.apple.TextEncoding"]
    var names = [CChar](repeating: 0, count: max(0, flistxattr(file, nil, 0, 0)))
    guard flistxattr(file, &names, names.count, 0) == names.count else { return }
    for name in names.split(separator: 0).map({ String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) })
        where !kept.contains(name)
        && xattr_preserve_for_intent(name, xattr_operation_intent_t(XATTR_OPERATION_INTENT_SAVE)) == 0 {
        fremovexattr(file, name, 0)
    }
}

public extension URL {
    /// Whether nothing is there. A place that the app may not look at counts as a file.
    var isMissingFile: Bool {
        var information = stat()
        return stat(path, &information) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    /// The same, but a symbolic link that leads nowhere is there. In the Trash a relative one does.
    var isMissingItem: Bool {
        var information = stat()
        return lstat(path, &information) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }
}
