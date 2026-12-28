import SiftKit
import SwiftUI

/// Opens GitHub with a report filled in, for the person to read and submit themselves.
enum ProblemReporter {
    /// The last thing Sift said went wrong, which a report from the menu includes.
    static var lastProblem: String?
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

    static func report(error: String? = nil) -> ProblemReport {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        return ProblemReport(
            version: AppVersion.label(Bundle.main.infoDictionary ?? [:]),
            system: "macOS \(system)", error: error ?? lastProblem, crash: crash,
            names: [NSFullUserName(), NSUserName()])
    }

    static func open(error: String? = nil) {
        NSWorkspace.shared.open(report(error: error).url)
    }
}
