import AVFoundation
import Testing

@testable import SiftKit

/// A call played through the Mac's speakers, so the microphone hears everyone. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct EchoTests {
    struct Line {
        let voice: String
        let start: Double
        let text: String
        var isOwner: Bool { voice == "Karen" }
    }

    static let script = [
        Line(voice: "Samantha", start: 0, text: "Good morning. Let's start with the website launch and then talk about hiring."),
        Line(voice: "Karen", start: 7, text: "Sounds good to me."),
        Line(voice: "Daniel", start: 9.5, text: "Testing finished last night. I will publish the release notes this afternoon."),
        Line(voice: "Karen", start: 13, text: "Wait, can you send them to me first?"),
        Line(voice: "Daniel", start: 17, text: "Sure, I will send you a draft before lunch."),
        Line(voice: "Samantha", start: 21, text: "Perfect. For hiring, I will call the two finalists tomorrow and book the interviews."),
        Line(voice: "Karen", start: 24, text: "I can join both interviews on Thursday."),
        Line(voice: "Samantha", start: 30, text: "Great. I will also order lunch for the whole team on Friday."),
        Line(voice: "Karen", start: 36, text: "Yes."),
        Line(voice: "Daniel", start: 38, text: "Then I will reserve the large meeting room for that."),
    ]

    func samples(_ line: Line, in folder: URL) throws -> [Float] {
        let url = folder.appending(path: "\(UUID().uuidString).wav")
        try Process.run(
            URL(filePath: "/usr/bin/say"),
            arguments: ["-v", line.voice, "-o", url.path, "--data-format=LEI16@16000", line.text]
        ).waitUntilExit()
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    func write(_ track: [Float], to path: String) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(track.count))!
        buffer.frameLength = AVAudioFrameCount(track.count)
        track.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: track.count) }
        try TrackWriter(url: URL(filePath: path), start: 0).append(buffer, at: 0)
    }

    @Test(arguments: [Float(0.12), 0.35]) func othersAreNotCreditedToTheOwner(leak: Float) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let recording = try engine.begin(app: "Zoom")
        var call = [Float](repeating: 0, count: 45 * 16_000), mic = call
        for line in Self.script {
            let offset = Int(line.start * 16_000)
            for (i, sample) in try samples(line, in: folder).enumerated() where offset + i < call.count {
                if line.isOwner { mic[offset + i] += sample } else { call[offset + i] += sample }
            }
        }
        var generator = SystemRandomNumberGenerator()
        for i in mic.indices {
            // The room adds a delay, a fainter reflection and some hiss.
            let direct = i >= 480 ? call[i - 480] : 0, reflected = i >= 1_900 ? call[i - 1_900] : 0
            mic[i] += leak * (direct + 0.4 * reflected) + Float.random(in: -0.003...0.003, using: &generator)
        }
        try write(mic, to: recording.micPath)
        try write(call, to: recording.callPath)
        let done = try await NotesPipeline(engine: engine).transcribe(
            try engine.finish(id: recording.id, onSpeakers: true))
        #expect(done.stage == .transcribed)
        let transcript = try String(
            contentsOf: URL(filePath: recording.micPath).deletingLastPathComponent()
                .appending(path: "transcript.md"), encoding: .utf8)
        print("ECHO leak \(leak)\n\(transcript)ECHO end")

        let mine = transcript.components(separatedBy: "\n\n").filter { $0.hasPrefix("**Sean**") }
        let certain = mine.filter { !$0.contains("(may be echo)") }.joined(separator: " ").lowercased()
        for theirs in ["finalists", "release notes", "order lunch", "reserve", "draft"] {
            #expect(!certain.contains(theirs), "credited to the owner: \(theirs)")
        }
        let all = mine.joined(separator: " ").lowercased()
        for said in ["sounds good", "send them to me", "both interviews"] {
            #expect(all.contains(said), "lost from the owner: \(said)")
        }
    }
}
