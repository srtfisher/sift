import Foundation
import Testing

@testable import Sift

@Suite(.serialized)
struct ProblemReporterTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func crash(at date: Date) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Sift-\(date.timeIntervalSinceReferenceDate).ips")
        let report = """
            {"timestamp":"then","app_version":"0.1.7","build_version":"61","bundleID":"test.sift"}
            {"exception":{"type":"EXC_BAD_ACCESS"},"faultingThread":0,"threads":[{"frames":[]}]}
            """
        try report.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    func find(at date: Date) -> String? {
        ProblemReporter.findCrash(in: folder, bundleID: "test.sift", defaults: defaults, now: date)?.reason
    }

    @Test func offersEachCrashOnceAndNoneFromBeforeItFirstLooked() throws {
        try crash(at: start.addingTimeInterval(-60))
        #expect(find(at: start) == nil)
        #expect(find(at: start.addingTimeInterval(10)) == nil)

        try crash(at: start.addingTimeInterval(20))
        #expect(find(at: start.addingTimeInterval(30)) == "EXC_BAD_ACCESS")
        #expect(find(at: start.addingTimeInterval(40)) == "EXC_BAD_ACCESS")
        #expect(ProblemReporter.report().crash?.version == "0.1.7 (61)")

        ProblemReporter.offeredCrash(defaults: defaults, now: start.addingTimeInterval(50))
        #expect(find(at: start.addingTimeInterval(60)) == nil)
    }

    @Test func forgetsACrashAfterAWeek() throws {
        _ = find(at: start)
        try crash(at: start.addingTimeInterval(20))
        #expect(find(at: start.addingTimeInterval(8 * 86_400)) == nil)
    }

    @Test func aReportFromTheMenuIncludesTheLastProblem() {
        ProblemReporter.lastProblem = "No space left"
        #expect(ProblemReporter.report().error == "No space left")
        #expect(ProblemReporter.report(error: "Other").error == "Other")
        ProblemReporter.lastProblem = nil
    }
}
