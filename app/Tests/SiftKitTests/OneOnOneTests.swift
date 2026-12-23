import Foundation
import Testing

@testable import SiftKit

/// Uses the real `claude` command. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct OneOnOneTests {
    @Test(arguments: [("Hi Sean, it's Priya. Can you write the release notes?", true), ("Can you write the release notes?", false)])
    func theOtherPersonIsNamedOnlyWhenKnown(line: String, isNamed: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "notes_dir = \"\(folder.path)/Notes\"\nuse_calendar = false\n"
            .write(to: folder.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let id = try engine.begin(app: "Zoom").id
        _ = try engine.finish(id: id, onSpeakers: false)
        _ = try engine.saveTranscript(
            id: id, mic: [Word(text: "Sure, will do.", start: 5, end: 6)],
            call: [Word(text: line, start: 0, end: 4)], turns: [])
        let done = try engine.writeNotes(id: id)
        let notes = try #require(done.folder)
        let transcript = try #require(try engine.read(folder: notes).transcript)
        #expect(transcript.contains("**Priya** 0:00") == isNamed)
        #expect(transcript.contains("**Them** 0:00") != isNamed)
    }
}
