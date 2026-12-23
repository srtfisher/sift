import AVFoundation
import Testing

@testable import SiftKit

/// Uses the real speech model. Run with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct LiveTranscriptTests {
    func speech(_ text: String, in folder: URL) throws -> AVAudioPCMBuffer {
        let url = folder.appending(path: "\(UUID().uuidString).wav")
        try Process.run(
            URL(filePath: "/usr/bin/say"),
            arguments: ["-v", "Samantha", "-o", url.path, "--data-format=LEI16@16000", text]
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

        let clock = ContinuousClock()
        let opened = clock.now
        var saidAt: ContinuousClock.Instant?
        for try await lines in LiveTranscript(engine: engine, recording: recording).lines() {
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
}

private actor Flag {
    private(set) var isSet = false
    func set() { isSet = true }
}
