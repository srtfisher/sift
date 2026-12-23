import Foundation
import Testing

@testable import SiftKit

/// Uses the real `claude` command. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct TemplatesTests {
    @Test func claudePicksTheTemplateThatFitsAndCanSwitch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "notes_dir = \"\(folder.path)/Notes\"\nuse_calendar = false\n"
            .write(to: folder.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")

        func notes(_ said: String, _ replied: String) throws -> (String, String) {
            let id = try engine.begin(app: "Zoom").id
            _ = try engine.finish(id: id, onSpeakers: false)
            _ = try engine.saveTranscript(
                id: id, mic: [Word(text: replied, start: 20, end: 25)],
                call: [Word(text: said, start: 0, end: 18)], turns: [])
            let done = try #require(try engine.writeNotes(id: id).folder)
            return (done, try engine.read(folder: done).notes)
        }
        let (folderName, standup) = try notes(
            "Morning standup. Priya here, I finished the login page and today I start on billing. I'm blocked until someone gives me the Stripe keys.",
            "Sean here. I shipped the search fix yesterday. I'll get you the keys this morning.")
        let (_, plain) = try notes(
            "Hi, it's the dentist's office. Your appointment moved to Tuesday at ten.", "Great, thanks.")
        let rewritten = try engine.rewrite(folder: folderName, template: "Brainstorm").notes
        print("TPL standup\n\(standup)\nTPL plain\n\(plain)\nTPL rewritten\n\(rewritten)\nTPL end")
        #expect(standup.contains("## Updates") && standup.contains("## Blocked"))
        #expect(!plain.contains("## Updates") && !plain.contains("## What they need"))
        #expect(!rewritten.contains("## Blocked"))
        #expect(try engine.undo(folder: folderName).notes == standup)
    }
}
