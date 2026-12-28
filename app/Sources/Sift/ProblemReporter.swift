import SiftKit
import SwiftUI

/// Opens GitHub with a report filled in, for the person to read and submit themselves.
enum ProblemReporter {
    /// The kind of thing that last went wrong, which a report from the menu includes.
    private(set) static var lastProblem: String?
    private(set) static var crash: CrashSummary?
    private static let seenKey = "crashesSeenUntil"

    /// Looks for a crash since the last one that was offered. The first look only starts the clock.
    static func findCrash(
        in folder: URL = URL.libraryDirectory.appending(path: "Logs/DiagnosticReports"),
        bundleID: String = Bundle.main.bundleIdentifier ?? "",
        defaults: UserDefaults = .standard, now: Date = .now
    ) -> CrashSummary? {
        guard let seen = defaults.object(forKey: seenKey) as? Date else {
            defaults.set(now, forKey: seenKey)
            return nil
        }
        crash = CrashSummary.latest(
            in: folder, bundleID: bundleID,
            after: max(seen, now.addingTimeInterval(-7 * 86_400)))
        return crash
    }

    static func offeredCrash(defaults: UserDefaults = .standard, now: Date = .now) {
        defaults.set(now, forKey: seenKey)
    }

    static func note(_ error: Error?) {
        lastProblem = error.map(kind)
    }

    /// Names an error without its message, which can quote a meeting.
    static func kind(of error: Error) -> String {
        let mirror = Mirror(reflecting: error)
        if mirror.displayStyle == .enum {
            return "\(type(of: error))" + (mirror.children.first?.label.map { ".\($0)" } ?? ".\(error)")
        }
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    static func report() -> ProblemReport {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        return ProblemReport(
            version: AppVersion.label(Bundle.main.infoDictionary ?? [:]),
            system: "macOS \(system)", error: lastProblem, crash: crash,
            names: [NSFullUserName(), NSUserName()])
    }

    static func open() {
        NSWorkspace.shared.open(report().url)
    }
}
