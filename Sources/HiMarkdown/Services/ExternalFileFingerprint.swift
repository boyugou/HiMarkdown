import Foundation

struct ExternalFileFingerprint: Equatable, Hashable {
    let exists: Bool
    let modificationDate: Date?
    let fileSize: UInt64?

    static let missing = ExternalFileFingerprint(exists: false, modificationDate: nil, fileSize: nil)
}

struct ExternalChangeWarning: Equatable {
    let url: URL
    let fingerprint: ExternalFileFingerprint
}
