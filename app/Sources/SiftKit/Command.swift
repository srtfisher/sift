import Foundation

/// What `sift://` links, and so Raycast, can ask for.
public enum Command: String, Sendable {
    case start, stop, toggle, library, notepad, settings

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "sift", let host = url.host()?.lowercased() else {
            return nil
        }
        self.init(rawValue: host)
    }
}

/// The link the web app opens after a Mac is approved there, carrying a one-time code.
public struct SyncLink: Equatable, Sendable {
    public let code: String

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "sift", url.host()?.lowercased() == "sync",
            url.path() == "/connected",
            let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value,
            !code.isEmpty
        else { return nil }
        self.code = code
    }
}
