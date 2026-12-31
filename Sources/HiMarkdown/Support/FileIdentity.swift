import Foundation

/// Tells a file or folder from another one that has the same path later. A disk can give the
/// number of a deleted file to a new one, but not its creation date as well.
struct FileIdentity: Hashable {
    private let device: dev_t
    private let number: ino_t
    private let seconds, nanoseconds: Int

    /// Nil when nothing is there, or the app may not look at it.
    init?(at url: URL, followingLinks: Bool = false) {
        var information = stat()
        let result = followingLinks ? stat(url.path, &information) : lstat(url.path, &information)
        guard result == 0 else { return nil }
        device = information.st_dev
        number = information.st_ino
        seconds = information.st_birthtimespec.tv_sec
        nanoseconds = information.st_birthtimespec.tv_nsec
    }
}
