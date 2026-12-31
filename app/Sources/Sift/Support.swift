import SiftKit
import SwiftUI

extension Color {
    nonisolated static let siftAccent = Color(
        nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 1, green: 0.54, blue: 0.46, alpha: 1)
                : NSColor(srgbRed: 0.79, green: 0.2, blue: 0.13, alpha: 1)
        })
}

extension ArchivedMeeting {
    var date: Date? { startedAt.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
}

extension Date {
    var dayTitle: String {
        if Calendar.current.isDateInToday(self) { return "Today" }
        if Calendar.current.isDateInYesterday(self) { return "Yesterday" }
        let sameYear = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
        let style = Date.FormatStyle.dateTime.weekday(.wide).month().day()
        return formatted(sameYear ? style : style.year())
    }
}

extension Recording {
    var date: Date { Date(timeIntervalSince1970: Double(startedAt) / 1000) }
    var displayTitle: String { title ?? app.map { "\($0) call" } ?? "Recording" }
}

extension RecordingProblem {
    var message: String {
        switch self {
        case .notSaving:
            "Sift can't save this recording. Check that your Mac has free space."
        case .microphone:
            "Sift lost the microphone, so it isn't recording your side. It will keep trying."
        case .callAudio:
            "Sift lost the call's sound, so it isn't recording the other side. It will keep trying."
        }
    }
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

/// How Sift's windows look, whatever the menu bar is doing.
nonisolated enum Appearance: String, CaseIterable {
    case system, light, dark

    init(stored: String?) {
        self = stored.flatMap(Appearance.init) ?? .system
    }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

extension NSColor {
    nonisolated convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    nonisolated static func dynamic(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            NSColor(
                hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }

    nonisolated static let siftButter = NSColor(hex: 0xFFD35C)
    /// Butter alone is too faint on white.
    nonisolated static let siftButterEdge = dynamic(light: 0xD69A12, dark: 0xFFD35C)
    nonisolated static let siftNavy = NSColor(hex: 0x14213A)
    nonisolated static let siftTitle = dynamic(light: 0x14213A, dark: 0xF2F4F7)
    nonisolated static let siftTag = NSColor(hex: 0xFDDD88)
    nonisolated static let siftTomato = dynamic(light: 0xC93321, dark: 0xF0533F)
    nonisolated static let siftSidebar = dynamic(light: 0xDFEBF0, dark: 0x202329)
    nonisolated static let siftPaper = dynamic(light: 0xFFFFFF, dark: 0x1A1C20)
    nonisolated static let siftSelection = dynamic(light: 0xFFFFFF, dark: 0x34383F)
    nonisolated static let siftDot = dynamic(light: 0x14213A, dark: 0xCFE4EC)
}

extension Color {
    /// Dark enough for white text in light and dark mode.
    static let siftFill = Color(.sRGB, red: 0.79, green: 0.2, blue: 0.13)
}

extension ShapeStyle where Self == Color {
    static var sift: Color { .siftAccent }
}
