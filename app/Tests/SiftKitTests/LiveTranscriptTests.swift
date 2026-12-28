import AVFoundation
import Testing

@testable import SiftKit

/// Uses the real speech model. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct LiveTranscriptTests {
    func speech(_ text: String, by voice: String = "Samantha", in folder: URL) throws -> AVAudioPCMBuffer {
        let url = folder.appending(path: "\(UUID().uuidString).wav")
        try Process.run(
            URL(filePath: "/usr/bin/say"),
            arguments: ["-v", voice, "-o", url.path, "--data-format=LEI16@16000", text]
        ).waitUntilExit()
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return buffer
    }

    /// Adds audio to both tracks in real time, as the recorders do, until canceled.
    func keepRecording(
        mic: TrackWriter, call: TrackWriter, from start: Double, saying late: AVAudioPCMBuffer,
        when ready: @escaping @Sendable () async -> Bool
    ) async throws {
        let silence = AVAudioPCMBuffer(pcmFormat: late.format, frameCapacity: 3_200)!
        silence.frameLength = 3_200
        memset(silence.floatChannelData![0], 0, 3_200 * MemoryLayout<Float>.size)
        var now = start
        var hasSpoken = false
        var quietUntil = 0.0
        while true {
            if !hasSpoken, await ready() {
                try call.append(late, at: now)
                quietUntil = now + Double(late.frameLength) / 16_000
                hasSpoken = true
            } else if now >= quietUntil {
                try call.append(silence, at: now)
            }
            try mic.append(silence, at: now)
            now += 0.2
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    @Test(.timeLimit(.minutes(1))) func showsWordsWhileTheRecordingGrows() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let recording = try engine.begin(app: "Zoom")
        nonisolated(unsafe) let mic = try TrackWriter(url: URL(filePath: recording.micPath), start: 0)
        nonisolated(unsafe) let call = try TrackWriter(url: URL(filePath: recording.callPath), start: 0)
        try call.append(speech("Before you opened this, we talked about the budget.", in: folder), at: 0)
        try mic.append(speech("I will send the slides tomorrow.", in: folder), at: 6)
        nonisolated(unsafe) let late = try speech("The launch moved to Friday afternoon.", in: folder)

        let caughtUp = Flag()
        let recorder = Task {
            try await keepRecording(mic: mic, call: call, from: 9, saying: late) { await caughtUp.isSet }
        }
        defer { recorder.cancel() }

        let names = LiveNames(engine: engine, recording: recording) { 0 }
        let clock = ContinuousClock()
        let opened = clock.now
        var saidAt: ContinuousClock.Instant?
        for try await lines in LiveTranscript(engine: engine, recording: recording, names: names).lines() {
            let theirs = lines.filter { !$0.isOwner }.map(\.text).joined(separator: " ").lowercased()
            let mine = lines.filter(\.isOwner).map(\.text).joined(separator: " ").lowercased()
            if saidAt == nil, theirs.contains("budget"), mine.contains("slides") {
                print("LIVE caught up in \(clock.now - opened)")
                saidAt = clock.now
                await caughtUp.set()
            }
            if let saidAt, theirs.contains("friday") {
                print("LIVE heard new speech in \(clock.now - saidAt)")
                #expect(lines.map(\.isOwner) == [false, true, false])
                #expect(lines[1].start > 4 && lines[2].start > lines[1].start)
                return
            }
        }
        Issue.record("The live transcript ended early")
    }

    /// Also asks the real `claude`.
    @Test(.timeLimit(.minutes(2))) func namesPeopleDuringTheCall() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let recording = try engine.begin(app: nil)
        do {
            _ = try TrackWriter(url: URL(filePath: recording.micPath), start: 0)
            let call = try TrackWriter(url: URL(filePath: recording.callPath), start: 0)
            var now = 0.0
            for (voice, text) in [
                ("Samantha", "Hi everyone, this is Priya. I think we should launch the website on Friday."),
                ("Daniel", "Hello, Marcus here. Friday works for me. I will finish testing by Thursday."),
                ("Samantha", "Great, thank you Marcus. Who is on call over the weekend?"),
                ("Daniel", "Let's leave that open until I have talked to the support team, Priya."),
            ] {
                let said = try speech(text, by: voice, in: folder)
                try call.append(said, at: now)
                now += Double(said.frameLength) / 16_000 + 0.8
            }
            let end = AVAudioPCMBuffer(
                pcmFormat: try speech("Bye.", in: folder).format, frameCapacity: 80_000)!
            end.frameLength = 80_000
            memset(end.floatChannelData![0], 0, 80_000 * MemoryLayout<Float>.size)
            try call.append(end, at: now)
        }
        let names = LiveNames(engine: engine, recording: recording) { 0 }
        for try await lines in LiveTranscript(engine: engine, recording: recording, names: names).lines() {
            guard lines.contains(where: { $0.speaker == "Marcus" }) else { continue }
            print("LIVE names \(lines.map { "\($0.speaker): \($0.text)" })")
            #expect(lines.map(\.speaker) == ["Priya", "Marcus", "Priya", "Marcus"])
            return
        }
        Issue.record("The live transcript ended early")
    }
}

private actor Flag {
    private(set) var isSet = false
    func set() { isSet = true }
}
