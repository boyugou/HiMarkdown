import Foundation

/// Identifies a regular file through an in-place rename. The creation date
/// distinguishes a later file if the volume reuses the same inode.
struct DocumentDiskIdentity: Equatable, Sendable {
    let volume: UInt64
    let inode: UInt64
    let createdAt: Date
    let linkCount: UInt64

    init?(attributes: [FileAttributeKey: Any]) {
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let volume = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
              let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value, inode != 0,
              let createdAt = attributes[.creationDate] as? Date,
              let linkCount = (attributes[.referenceCount] as? NSNumber)?.uint64Value else { return nil }
        self.volume = volume
        self.inode = inode
        self.createdAt = createdAt
        self.linkCount = linkCount
    }

    static func read(at url: URL) -> Self? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return Self(attributes: attributes)
    }
}

struct ExternalFileFingerprint: Equatable, Hashable {
    let exists: Bool
    let modificationDate: Date?
    let fileSize: UInt64?

    static let missing = ExternalFileFingerprint(exists: false, modificationDate: nil, fileSize: nil)
}

struct ExternalChangeWarning: Equatable, Sendable {
    let url: URL
    let fingerprint: ExternalFileFingerprint
}
