import Foundation
import Testing

@testable import SiftKit

struct ProblemReportTests {
    static let crashReport = """
        {"app_name":"Sift","timestamp":"2026-12-28 13:24:02.00 -0500","app_version":"0.1.7","build_version":"61","bundleID":"com.srtfisher.sift","bug_type":"309"}
        {
          "exception": {"type": "EXC_BREAKPOINT", "signal": "SIGTRAP"},
          "faultingThread": 1,
          "threads": [
            {"frames": [{"imageIndex": 1, "symbol": "mach_msg", "symbolLocation": 8, "imageOffset": 4}]},
            {"queue": "sift.call-audio.writing", "frames": [
              {"imageIndex": 1, "symbol": "_assertionFailure", "symbolLocation": 176, "imageOffset": 99},
              {"imageIndex": 0, "symbol": "TrackWriter.convert(_:)", "symbolLocation": 732, "imageOffset": 3952928},
              {"imageIndex": 0, "imageOffset": 4096},
              {"imageIndex": 9, "imageOffset": 16}
            ]}
          ],
          "usedImages": [{"name": "Sift", "path": "/Applications/Sift.app/Contents/MacOS/Sift"}, {"name": "libswiftCore.dylib"}]
        }
        """

    var crash: CrashSummary {
        get throws { try #require(CrashSummary(report: Self.crashReport, bundleID: "com.srtfisher.sift")) }
    }

    @Test func readsTheFailingThreadOfACrash() throws {
        let crash = try crash
        #expect(crash.version == "0.1.7 (61)")
        #expect(crash.reason == "EXC_BREAKPOINT (SIGTRAP) on sift.call-audio.writing")
        #expect(
            crash.frames == [
                "libswiftCore.dylib  _assertionFailure + 176",
                "Sift  TrackWriter.convert(_:) + 732",
                "Sift  0x1000",
                "?  0x10",
            ])
        #expect(crash.culprit == "TrackWriter.convert(_:)")
    }

    @Test(arguments: ["", "not a report", "{}\n{}", "{\"bundleID\":\"com.srtfisher.sift\"}\n[1]"])
    func ignoresWhatIsNotACrashOfThisApp(report: String) {
        #expect(CrashSummary(report: report, bundleID: "com.srtfisher.sift") == nil)
        #expect(CrashSummary(report: Self.crashReport, bundleID: "com.example.other") == nil)
    }

    @Test func findsTheNewestCrashSinceTheLastLook() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let now = Date.now
        for (name, version, age) in [("Sift-1.ips", "0.1.5", 300.0), ("Sift-2.ips", "0.1.6", 100), ("Other.ips", "9", 10)] {
            let file = folder.appending(path: name)
            let text = name == "Other.ips" ? "junk" : Self.crashReport.replacing("0.1.7", with: version)
            try text.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: file.path)
        }
        let latest = { CrashSummary.latest(in: folder, bundleID: "com.srtfisher.sift", after: now.addingTimeInterval(-$0)) }
        #expect(latest(1_000)?.version == "0.1.6 (61)")
        #expect(latest(50) == nil)
        #expect(CrashSummary.latest(in: folder.appending(path: "missing"), bundleID: "x", after: .distantPast) == nil)
    }

    @Test func leavesOutPathsAndTheOwnersName() {
        let report = ProblemReport(
            version: "0.1.7 (61)", system: "macOS 27.2",
            error: "Could not write /Users/ada/Notes/2026-12-01 1400 Acme merger/Notes.md: No space left. Ask Ada Park or ada.",
            names: ["Ada Park", "ada", "al"])
        #expect(report.redactedError == "Could not write [a file]: No space left. Ask [name] or [name].")
        #expect(!report.body.contains("Acme") && !report.title.contains("Acme"))
        #expect(ProblemReport.redact("Signal lost on ~/Notes/Plan.md", names: ["al"]) == "Signal lost on [a file]")
    }

    @Test func opensAFilledInIssueOnGitHub() throws {
        let report = ProblemReport(version: "0.1.7 (61)", system: "macOS 27.2", crash: try crash)
        let address = try #require(URLComponents(url: report.url, resolvingAgainstBaseURL: false))
        #expect(report.url.absoluteString.hasPrefix("https://github.com/srtfisher/sift/issues/new?"))
        #expect(!(address.percentEncodedQuery ?? "+").contains("+"))
        let fields = Dictionary(uniqueKeysWithValues: (address.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(fields["title"] == "Crash: TrackWriter.convert(_:)")
        #expect(fields["body"]?.contains("Sift  TrackWriter.convert(_:) + 732") == true)
        #expect(fields["body"]?.contains("Sift 0.1.7 (61), macOS 27.2") == true)
    }

    @Test func aPlainReportHasNoTitleAndAnErrorNamesItself() {
        #expect(ProblemReport(version: "1", system: "macOS").title == "")
        #expect(ProblemReport(version: "1", system: "macOS", error: "No disk").title == "Problem: No disk")
    }

    @Test func aLongCrashStillFitsInAnAddress() throws {
        let frames = (0..<400).map { #"{"imageIndex": 0, "symbol": "closure #\#($0) in LiveTranscriptView.body.getter", "symbolLocation": 12}"# }
        let long = Self.crashReport.replacing(#"{"imageIndex": 9, "imageOffset": 16}"#, with: frames.joined(separator: ","))
        let crash = try #require(CrashSummary(report: long, bundleID: "com.srtfisher.sift"))
        #expect(crash.frames.count > 400)
        let url = ProblemReport(version: "1", system: "macOS", error: String(repeating: "é", count: 5_000), crash: crash).url
        #expect(url.absoluteString.count <= 6_000)
    }
}
