import AVFoundation
import Testing

@testable import SiftKit

struct TrackWriterTests {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")

    func tone(seconds: Double, rate: Double = 48_000, channels: UInt32 = 1) -> AVAudioPCMBuffer {
        let layout = AVAudioChannelLayout(
            layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false,
            channelLayout: layout)
        let frames = AVAudioFrameCount(seconds * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<Int(channels) {
            for frame in 0..<Int(frames) {
                buffer.floatChannelData![channel][frame] = sinf(Float(frame) * 440 * 6.28 / Float(rate)) / 2
            }
        }
        return buffer
    }

    func loudness(from start: Double, to end: Double) throws -> Float {
        let file = try AVAudioFile(forReading: url)
        file.framePosition = AVAudioFramePosition(start * 16_000)
        let frames = AVAudioFrameCount((end - start) * 16_000)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
        try file.read(into: buffer, frameCount: frames)
        return (0..<Int(buffer.frameLength)).map { abs(buffer.floatChannelData![0][$0]) }.max() ?? 0
    }

    var seconds: Double {
        get throws { Double(try AVAudioFile(forReading: url).length) / 16_000 }
    }

    @Test func tellsSoundFromSilence() {
        let silence = tone(seconds: 0.1)
        memset(silence.floatChannelData![0], 0, Int(silence.frameLength) * MemoryLayout<Float>.size)
        #expect(!TrackWriter.hasSound(silence))
        #expect(TrackWriter.hasSound(tone(seconds: 0.1)))
    }

    @Test func skipsSoundFromADeviceWithNoSampleRate() throws {
        var description = AudioStreamBasicDescription(
            mSampleRate: 0, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1,
            mBitsPerChannel: 32, mReserved: 0)
        let format = try #require(AVAudioFormat(streamDescription: &description))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480))
        buffer.frameLength = 480
        let writer = try TrackWriter(url: url, start: 100)
        try writer.append(buffer, at: 100)
        try writer.append(tone(seconds: 1), at: 100)
        #expect(abs(try seconds - 1) < 0.05)
    }

    @Test func fillsGapsWithSilenceSoLaterSoundStaysInPlace() throws {
        let writer = try TrackWriter(url: url, start: 100)
        try writer.append(tone(seconds: 1), at: 100)
        try writer.append(tone(seconds: 1), at: 105)
        #expect(abs(try seconds - 6) < 0.05)
        #expect(try loudness(from: 2, to: 4.5) == 0)
        #expect(try loudness(from: 5.1, to: 5.9) > 0.4)
    }

    @Test func ignoresAudioThatWasAlreadyWritten() throws {
        let writer = try TrackWriter(url: url, start: 0)
        try writer.append(tone(seconds: 2), at: 0)
        try writer.append(tone(seconds: 0.5), at: 1)
        #expect(abs(try seconds - 2) < 0.05)
    }

    @Test func smallTimingJitterAddsNothing() throws {
        let writer = try TrackWriter(url: url, start: 0)
        for i in 0..<100 {
            try writer.append(tone(seconds: 0.1), at: Double(i) * 0.1 + (i % 2 == 0 ? 0.02 : 0))
        }
        #expect(abs(try seconds - 10) < 0.05)
    }

    @Test func survivesADeviceChange() throws {
        let writer = try TrackWriter(url: url, start: 0)
        try writer.append(tone(seconds: 1, rate: 48_000, channels: 3), at: 0)
        try writer.append(tone(seconds: 1, rate: 24_000), at: 1)
        #expect(abs(try seconds - 2) < 0.1)
        #expect(try loudness(from: 0.2, to: 0.8) > 0.4)
        #expect(try loudness(from: 1.2, to: 1.8) > 0.4)
    }

    @Test func knowsSilenceFromSound() throws {
        let writer = try TrackWriter(url: url, start: 0)
        let silence = tone(seconds: 1)
        memset(silence.floatChannelData![0], 0, 48_000 * 4)
        try writer.append(silence, at: 0)
        #expect(!writer.heardSound)
        try writer.append(tone(seconds: 1), at: 1)
        #expect(writer.heardSound)
    }

    @Test func carriesOnWithAFileLeftByACrash() throws {
        let crashed = try TrackWriter(url: url, start: 100)
        try crashed.append(tone(seconds: 3), at: 100)
        let writer = try TrackWriter(resuming: url, start: 500)
        #expect(writer.heardSound)
        try writer.append(tone(seconds: 1), at: 510)
        #expect(abs(try seconds - 11) < 0.1)
        #expect(try loudness(from: 0.2, to: 2.8) > 0.4)
        #expect(try loudness(from: 3.2, to: 9.8) == 0)
        #expect(try loudness(from: 10.2, to: 10.8) > 0.4)
        withExtendedLifetime(crashed) {}
    }

    @Test func carriesOnWhenNothingHadBeenHeard() throws {
        try Data().write(to: url)
        let writer = try TrackWriter(resuming: url, start: 0)
        #expect(!writer.heardSound)
        try writer.append(tone(seconds: 1), at: 5)
        #expect(abs(try seconds - 6) < 0.1)
    }

    /// Needs `SIFT_SMALL_DISK`, a folder on a disk with less than 2 MB free.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SIFT_SMALL_DISK"] != nil))
    func noticesAFullDisk() throws {
        let disk = URL(filePath: ProcessInfo.processInfo.environment["SIFT_SMALL_DISK"]!)
        let writer = try TrackWriter(url: disk.appending(path: "mic.caf"), start: 0)
        writer.record(tone(seconds: 1), at: 0)
        #expect(!writer.isFailing)
        for second in 1..<120 { writer.record(tone(seconds: 1), at: Double(second)) }
        #expect(writer.isFailing)
    }

    @Test func aFileLeftOpenByACrashIsReadable() throws {
        let writer = try TrackWriter(url: url, start: 0)
        try writer.append(tone(seconds: 3), at: 0)
        let copy = url.appendingPathExtension("caf")
        try FileManager.default.copyItem(at: url, to: copy)
        #expect(try AVAudioFile(forReading: copy).length > 40_000)
        withExtendedLifetime(writer) {}
    }
}
