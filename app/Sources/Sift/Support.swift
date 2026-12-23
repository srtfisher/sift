import SiftKit
import SwiftUI

extension Color {
    nonisolated static let siftAccent = Color(
        nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 0.45, green: 0.75, blue: 0.58, alpha: 1)
                : NSColor(srgbRed: 0.16, green: 0.45, blue: 0.32, alpha: 1)
        })
}

extension ArchivedMeeting {
    var date: Date? { startedAt.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
}

extension Recording {
    var date: Date { Date(timeIntervalSince1970: Double(startedAt) / 1000) }
    var displayTitle: String { title ?? app.map { "\($0) call" } ?? "Recording" }
}

@concurrent
nonisolated func offMain<T: Sendable>(_ work: @Sendable () throws -> T) async throws -> T {
    try work()
}

extension URL {
    var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

/// When Sift shows up in the Dock and app switcher. macOS does not offer one without the other.
nonisolated enum AppPresence {
    static func policy(showsInDock: Bool, hasOpenWindow: Bool) -> NSApplication.ActivationPolicy {
        showsInDock || hasOpenWindow ? .regular : .accessory
    }

    /// Whether becoming the active app means the owner switched to Sift and expects to see it.
    /// Opening Sift, a `sift://` link or a dialog also make it active.
    static func opensWindow(
        showsInDock: Bool, hasOpenWindow: Bool, activatedOtherwise: Bool
    ) -> Bool {
        showsInDock && !hasOpenWindow && !activatedOtherwise
    }
}

/// Calls back shortly after anything inside a folder changes.
nonisolated final class FolderWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private let changed: @Sendable () -> Void

    init(path: String, changed: @escaping @Sendable () -> Void) {
        self.changed = changed
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        stream = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue().changed()
            },
            &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

extension Color {
    /// Dark enough for white text in light and dark mode.
    static let siftFill = Color(.sRGB, red: 0.16, green: 0.45, blue: 0.32)
}

extension ShapeStyle where Self == Color {
    static var sift: Color { .siftAccent }
}
