/// What happens to the links that other documents have to a file or folder, when that gets
/// another name or place.
public enum MovedLinksPolicy: String, CaseIterable, Identifiable, Sendable {
    case ask
    case update
    case leave

    public var id: String { rawValue }
}
