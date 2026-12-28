import AVFoundation
import Testing

@testable import SiftKit

struct MicRecorderTests {
    func description(rate: Double, channels: UInt32) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked, mBytesPerPacket: 4 * channels,
            mFramesPerPacket: 1, mBytesPerFrame: 4 * channels, mChannelsPerFrame: channels,
            mBitsPerChannel: 32, mReserved: 0)
    }

    func copy(_ samples: inout [Float], channels: UInt32, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        samples.withUnsafeMutableBytes {
            AVAudioPCMBuffer.copy(
                AudioBuffer(
                    mNumberChannels: channels, mDataByteSize: UInt32($0.count),
                    mData: $0.baseAddress),
                format: format)
        }
    }

    @Test(arguments: [(24_000.0, 1), (48_000.0, 2), (48_000.0, 3)] as [(Double, UInt32)])
    func writesWhatTheMicrophoneHeard(rate: Double, channels: UInt32) throws {
        let format = try #require(
            AVAudioFormat(microphone: description(rate: rate, channels: channels)))
        var samples = [Float](repeating: 0.5, count: Int(rate) * Int(channels))
        let buffer = try #require(copy(&samples, channels: channels, format: format))
        #expect(buffer.frameLength == AVAudioFrameCount(rate))

        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        let writer = try TrackWriter(url: url, start: 0)
        try writer.append(buffer, at: 0)
        #expect(writer.heardSound)
        #expect(abs(Double(try AVAudioFile(forReading: url).length) / 16_000 - 1) < 0.1)
    }

    @Test func skipsSoundThatDoesNotMatchTheFormat() throws {
        let format = try #require(AVAudioFormat(microphone: description(rate: 48_000, channels: 2)))
        var samples = [Float](repeating: 0.5, count: 480)
        #expect(copy(&samples, channels: 1, format: format) == nil)
    }

    @Test func aMissingMicrophoneHasNoFormat() {
        #expect(AVAudioFormat(microphone: AudioStreamBasicDescription()) == nil)
    }
}
