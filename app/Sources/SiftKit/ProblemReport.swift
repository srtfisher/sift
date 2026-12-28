import Foundation

/// What macOS wrote down about a time Sift quit unexpectedly.
public struct CrashSummary: Equatable, Sendable {
    public let when: String
    public let version: String
    public let reason: String
    /// Where each step of the failing thread was, innermost first.
    public let frames: [String]

    /// Reads a report from `~/Library/Logs/DiagnosticReports`: one line of JSON, then a JSON document.
    public init?(report: String, bundleID: String) {
        let parts = report.split(separator: "\n", maxSplits: 1)
        guard parts.count == 2,
            let header = Self.object(parts[0]),
            let body = Self.object(parts[1]),
            header["bundleID"] as? String == bundleID,
            let threads = body["threads"] as? [[String: Any]]
        else { return nil }

        when = header["timestamp"] as? String ?? "an unknown time"
        version = "\(header["app_version"] as? String ?? "?") (\(header["build_version"] as? String ?? "?"))"
        let exception = body["exception"] as? [String: Any] ?? [:]
        let thread = (body["faultingThread"] as? Int).flatMap { threads.indices.contains($0) ? threads[$0] : nil }
        reason = [
            exception["type"] as? String,
            (exception["signal"] as? String).map { "(\($0))" },
            (thread?["queue"] as? String).map { "on \($0)" },
        ].compactMap(\.self).joined(separator: " ")

        let images = body["usedImages"] as? [[String: Any]] ?? []
        frames = (thread?["frames"] as? [[String: Any]] ?? []).map { frame in
            let index = frame["imageIndex"] as? Int ?? -1
            let image = images.indices.contains(index) ? images[index]["name"] as? String : nil
            let place =
                if let symbol = frame["symbol"] as? String {
                    "\(symbol) + \(frame["symbolLocation"] as? Int ?? 0)"
                } else {
                    "0x" + String(frame["imageOffset"] as? Int ?? 0, radix: 16)
                }
            return "\(image ?? "?")  \(place)"
        }
    }

    /// The newest report about this app that was written after `date`.
    public static func latest(in folder: URL, bundleID: String, after date: Date) -> CrashSummary? {
        let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        return (files ?? [])
            .filter { $0.pathExtension == "ips" }
            .compactMap { file -> (Date, URL)? in
                let written = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate
                return written.flatMap { $0 > date ? ($0, file) : nil }
            }
            .sorted { $0.0 > $1.0 }
            .lazy
            .compactMap { (try? String(contentsOf: $0.1, encoding: .utf8)).flatMap { CrashSummary(report: $0, bundleID: bundleID) } }
            .first
    }

    /// The first step in Sift's own code, which says more than the system's.
    var culprit: String? {
        frames.first { $0.hasPrefix("Sift ") }?.dropFirst(4).trimmingCharacters(in: .whitespaces)
            .components(separatedBy: " + ").first
    }

    private static func object(_ text: Substring) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
}

/// A problem written up for GitHub. The page it opens is public, and nothing is sent until the
/// person submits it there, so it carries no names, paths or words from a meeting.
public struct ProblemReport {
    public static let page = "https://github.com/srtfisher/sift/issues/new"
    /// GitHub refuses addresses much longer than this.
    static let longestAddress = 6_000

    public var version: String
    public var system: String
    public var error: String?
    public var crash: CrashSummary?
    /// The owner's names, which are taken out of the error.
    public var names: [String]

    public init(version: String, system: String, error: String? = nil, crash: CrashSummary? = nil, names: [String] = []) {
        self.version = version
        self.system = system
        self.error = error
        self.crash = crash
        self.names = names
    }

    public var title: String {
        if let crash { return String("Crash: \(crash.culprit ?? crash.reason)".prefix(100)) }
        if let error = redactedError { return String("Problem: \(error)".prefix(100)) }
        return ""
    }

    public var body: String { body(frames: 30) }

    public var url: URL {
        var frames = 30
        while true {
            var address = URLComponents(string: Self.page)!
            address.queryItems = [
                URLQueryItem(name: "title", value: title),
                URLQueryItem(name: "body", value: body(frames: frames)),
            ]
            // A plus sign in a query means a space.
            address.percentEncodedQuery = address.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
            if let url = address.url, url.absoluteString.count <= Self.longestAddress || frames == 0 {
                return url
            }
            frames -= 1
        }
    }

    var redactedError: String? {
        error.map { Self.redact(String($0.prefix(500)), names: names) }
    }

    private func body(frames: Int) -> String {
        var parts = [
            "<!-- Say what you were doing when this happened. This page is public, so check that nothing below is private. -->",
            "Sift \(version), \(system)",
        ]
        if let error = redactedError {
            parts.append("**Sift said**\n\n```\n\(error)\n```")
        }
        if let crash {
            let steps = crash.frames.prefix(frames).joined(separator: "\n")
            parts.append(
                "**Sift \(crash.version) quit unexpectedly** at \(crash.when)\n\n```\n\(crash.reason)\n\(steps)\n```")
        }
        return parts.joined(separator: "\n\n")
    }

    /// Takes out file paths, which hold meeting titles, and the owner's names.
    static func redact(_ text: String, names: [String]) -> String {
        var text = text.replacing(/(?:~|\/(?:Users|Volumes|private|var|tmp))\/[^:\n]*/, with: "[a file]")
        for name in names where name.count > 2 {
            text = text.replacingOccurrences(
                of: "\\b\(NSRegularExpression.escapedPattern(for: name))\\b", with: "[name]",
                options: [.regularExpression, .caseInsensitive])
        }
        return text
    }
}
