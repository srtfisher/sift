import Foundation

/// What `sift://` links, and so Raycast, can ask for.
public enum Command: String, Sendable {
    case start, stop, toggle, library, notepad

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "sift", let host = url.host()?.lowercased() else {
            return nil
        }
        self.init(rawValue: host)
    }
}
