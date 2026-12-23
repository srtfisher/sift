import Foundation
import Testing

@testable import SiftKit

/// Uses the real `claude` command. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct TagsTests {
    @Test func claudeReusesTheOwnersTags() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        for (name, tag, body) in [("A", "recruiting", "Interview plan for the designer role."), ("B", "acme", "Acme contract renewal.")] {
            let meeting = folder.appending(path: "Notes/\(name)")
            try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
            try "---\ntitle: \(name)\ntags: [\(tag)]\n---\n\n\(body)\n"
                .write(to: meeting.appending(path: "Notes.md"), atomically: true, encoding: .utf8)
        }
        let untagged = folder.appending(path: "Notes/C")
        try FileManager.default.createDirectory(at: untagged, withIntermediateDirectories: true)
        try "Two strong candidates for the engineering job. Offers go out Friday."
            .write(to: untagged.appending(path: "Notes.md"), atomically: true, encoding: .utf8)
        try "notes_dir = \"\(folder.path)/Notes\"\nuse_calendar = false\n"
            .write(to: folder.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")

        let suggested = try engine.suggestTags(folder: "C")
        let id = try engine.begin(app: "Zoom").id
        _ = try engine.finish(id: id, onSpeakers: false)
        _ = try engine.saveTranscript(
            id: id, mic: [],
            call: [Word(text: "Let's plan next week's interviews for the open sales job. Dana screens resumes by Tuesday.", start: 0, end: 9)],
            turns: [])
        let done = try engine.writeNotes(id: id)
        let written = try engine.search(query: "").first { $0.folder == done.folder }?.tags ?? []
        print("TAGS suggested \(suggested) written \(written)")
        #expect(suggested.contains("recruiting") && !suggested.contains("acme"))
        #expect(written.contains("recruiting") && !written.contains("acme"))
    }
}
