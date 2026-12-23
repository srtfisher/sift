import AVFoundation
import Testing

@testable import SiftKit

/// An hour-long call, using the real speech models. Takes a few minutes, so it runs
/// only with SIFT_LONG=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_LONG"] != nil))
struct LongCallTests {
    static let lines: [(voice: String, text: String)] = [
        ("Samantha", "Let's go through the launch plan and make sure that everyone knows what they are doing this week."),
        ("Daniel", "The testing is nearly finished, but we found two problems with the payment page on older phones."),
        ("Karen", "I can look at the payment page tomorrow morning if someone sends me the details tonight."),
        ("Samantha", "That would help. We also need to decide who is going to talk to the client about the new date."),
        ("Daniel", "I spoke with them on Monday and they were relaxed about it, so a short email should be enough."),
        ("Karen", "Then I will write the email and share a draft with both of you before lunch."),
    ]

    func speak(_ line: (voice: String, text: String), in folder: URL) throws -> AVAudioPCMBuffer {
        let url = folder.appending(path: "\(UUID().uuidString).wav")
        try Process.run(
            URL(filePath: "/usr/bin/say"),
            arguments: ["-v", line.voice, "-o", url.path, "--data-format=LEI16@16000", line.text]
        ).waitUntilExit()
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return buffer
    }

    func memory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Int(info.phys_footprint) / 1_048_576
    }

    @Test func anHourBecomesNotes() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "notes_dir = \"\(folder.path)/Notes\"\nuse_calendar = false\n"
            .write(to: folder.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let recording = try engine.begin(app: "Zoom")
        let spoken = try Self.lines.map { ($0.voice, try speak($0, in: folder)) }
        do {
            let mic = try TrackWriter(url: URL(filePath: recording.micPath), start: 0)
            let call = try TrackWriter(url: URL(filePath: recording.callPath), start: 0)
            var now = 0.0
            while now < 3600 {
                for (voice, audio) in spoken {
                    try (voice == "Karen" ? mic : call).append(audio, at: now)
                    now += Double(audio.frameLength) / 16_000 + 0.7
                }
            }
        }
        let base = memory()
        let pipeline = NotesPipeline(engine: engine)
        let clock = ContinuousClock()
        var done = try engine.finish(id: recording.id, onSpeakers: false)
        let speech = try await clock.measure { done = try await pipeline.transcribe(done) }
        let writing = try await clock.measure { done = try await pipeline.writeNotes(done) }
        let text = try engine.read(folder: try #require(done.folder))
        let transcript = try #require(text.transcript)
        print("LONG transcript \(speech), notes \(writing), memory \(base) -> \(memory()) MB")
        print("LONG \(transcript.split(whereSeparator: \.isWhitespace).count) words; notes: \(text.notes.replacing("\n", with: " | "))")
        #expect(transcript.split(whereSeparator: \.isWhitespace).count > 10_000)
        #expect(transcript.contains("** 59:"))
        #expect(Set(transcript.matches(of: /\*\*(.+?)\*\* \d/).map { String($0.1) }).count == 3)
        #expect(text.notes.contains("## Your action items"))
    }
}
