import Foundation
import Testing

@testable import SiftKit

/// Uses the real `claude` command. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct JottingsTests {
    @Test func aFewTypedWordsSteerTheNotes() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "notes_dir = \"\(folder.path)/Notes\"\nuse_calendar = false\n"
            .write(to: folder.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let id = try engine.begin(app: "Zoom").id
        _ = try engine.finish(id: id, onSpeakers: false)
        try engine.saveJottings(id: id, text: "- parking\n- ask Dana re: insurance")
        let said = "We are launching Friday. By the way the parking garage closes at seven from January. Marketing wants new photos."
        _ = try engine.saveTranscript(
            id: id, mic: [], call: [Word(text: said, start: 0, end: 12)], turns: [])
        let done = try engine.writeNotes(id: id)
        let text = try engine.read(folder: try #require(done.folder))
        print("JOT\n\(text.notes)")
        #expect(text.notes.contains("seven") || text.notes.contains("7"))
        #expect(text.notes.contains("Dana") && text.notes.contains("Friday"))
    }
}
