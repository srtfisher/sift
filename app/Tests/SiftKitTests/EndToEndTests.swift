import AVFoundation
import Testing

@testable import SiftKit

/// Uses the real speech models and the real `claude` command. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct EndToEndTests {
    struct Line {
        let voice: String?
        let start: TimeInterval
        let text: String
    }

    static let script = [
        Line(voice: "Samantha", start: 0, text: "Hi everyone, this is Priya. Let's talk about the website launch. I think we should launch on Friday."),
        Line(voice: "Daniel", start: 9, text: "This is Marcus. Friday works for me. I will finish the testing by Thursday afternoon."),
        Line(voice: nil, start: 18, text: "Sounds good. Friday it is. I will send the budget to the client tomorrow morning."),
        Line(voice: "Samantha", start: 27, text: "Great, so that is decided. One thing we have not figured out is who will be on call over the weekend."),
        Line(voice: "Daniel", start: 36, text: "Let's leave that open until we have talked to the support team."),
    ]

    func speak(_ line: Line, in folder: URL) throws -> AVAudioPCMBuffer {
        let url = folder.appending(path: "\(UUID().uuidString).wav")
        let say = try Process.run(
            URL(filePath: "/usr/bin/say"),
            arguments: ["-v", line.voice ?? "Karen", "-o", url.path, "--data-format=LEI16@22050", line.text])
        say.waitUntilExit()
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return buffer
    }

    @Test func aSpokenCallBecomesNotes() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "notes_dir = \"\(folder.path)/Notes\"\nuse_calendar = false\n"
            .write(to: folder.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let recording = try engine.begin(app: "Zoom")
        do {
            let mic = try TrackWriter(url: URL(filePath: recording.micPath), start: 0)
            let call = try TrackWriter(url: URL(filePath: recording.callPath), start: 0)
            for line in Self.script {
                try (line.voice == nil ? mic : call).append(speak(line, in: folder), at: line.start)
            }
        }
        let clock = ContinuousClock()
        let started = clock.now
        let done = try await NotesPipeline(engine: engine).run(
            try engine.finish(id: recording.id, onSpeakers: false))
        #expect(done.stage == .noted)
        let text = try engine.read(folder: #require(done.folder))
        let transcript = try #require(text.transcript)
        print("TOOK \(clock.now - started)\nFOLDER \(done.folder!)\n\(text.notes)\n=====\n\(transcript)")

        let speakers = Set(transcript.matches(of: /\*\*(.+?)\*\* \d/).map { String($0.1) })
        #expect(speakers.contains("Sean") && speakers.count == 3)
        #expect(text.notes.contains("budget") && text.notes.contains("## Decisions"))

        let revised = try engine.revise(
            folder: done.folder!, instruction: "Change the budget item to say it goes out Monday. Nothing else.")
        print("===== REVISED\n\(revised.notes)")
        #expect(revised.notes.contains("Monday") && engine.canUndo(folder: done.folder!))
        #expect(try engine.undo(folder: done.folder!).notes == text.notes)
    }
}
