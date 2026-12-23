import AppKit

/// Adds Sift's commands to Raycast, the way Raycast's own `ray` command adds an extension.
enum Raycast {
    private static let bundleID = "com.raycast.macos"
    private static let folder = URL.homeDirectory.appending(path: ".config/raycast/extensions/sift")
    private static var bundled: URL? {
        Bundle.main.url(forResource: "raycast", withExtension: nil)
    }
    private static var app: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    /// The links below have only been tried with Raycast 2.
    static var isSupported: Bool {
        guard bundled != nil, let app,
            let version = Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String,
            let major = version.split(separator: ".").first.flatMap({ Int($0) })
        else { return false }
        return major >= 2
    }

    /// Raycast deletes the folder when the extension is uninstalled.
    static var hasSift: Bool {
        guard let bundled else { return false }
        return FileManager.default.contentsEqual(atPath: bundled.path, andPath: folder.path)
    }

    static func addSift() async throws {
        guard let bundled, let app else { throw CocoaError(.fileNoSuchFile) }
        let files = FileManager.default
        try files.createDirectory(
            at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
        try files.copyItem(at: bundled, to: folder)

        let wasRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleID
        ).isEmpty
        try await send("build-success", to: app)
        // Takes the commands out of Raycast's Development section. It cancels an install that is
        // still under way, so it is skipped while Raycast is starting up.
        if wasRunning {
            try await Task.sleep(for: .seconds(2))
            try await send("stop", to: app)
        }
    }

    private static func send(_ event: String, to app: URL) async throws {
        let link = URL(string: "raycast://cli/sift/\(event)")!
            .appending(queryItems: [URLQueryItem(name: "cwd", value: folder.path)])
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await NSWorkspace.shared.open(
            [link], withApplicationAt: app, configuration: configuration)
    }
}
