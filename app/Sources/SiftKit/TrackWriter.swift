@preconcurrency import AVFoundation

/// Writes one side of a call as 16 kHz mono, keeping every sound at the moment it happened.
///
/// Not thread-safe: each recorder uses its writer from a single queue.
public final class TrackWriter {
    public static let sampleRate = 16_000.0
    private static let tolerance = AVAudioFramePosition(sampleRate / 10)

    private let file: AVAudioFile
    private let start: TimeInterval
    private var converter: AVAudioConverter?
    public private(set) var heardSound = false
    /// Whether the latest sound could not be saved, as when the disk is full.
    public private(set) var isFailing = false

    /// `start` and the times passed to `append` are in seconds of host time.
    public init(url: URL, start: TimeInterval) throws {
        self.start = start
        file = try Self.create(url)
    }

    /// Carries on with a file that an earlier writer left behind.
    ///
    /// Core Audio can only write a file from its beginning, so this copies it. The old file stays
    /// in place until the copy is complete.
    public init(resuming url: URL, start: TimeInterval) throws {
        self.start = start
        guard let old = try Self.existing(url) else {
            file = try Self.create(url)
            return
        }
        let copy = url.deletingLastPathComponent().appending(path: "resumed-\(url.lastPathComponent)")
        file = try Self.create(copy)
        guard let chunk = AVAudioPCMBuffer(
            pcmFormat: old.processingFormat, frameCapacity: AVAudioFrameCount(Self.sampleRate * 10))
        else { throw CocoaError(.fileReadUnknown) }
        while old.framePosition < old.length {
            try old.read(into: chunk)
            guard chunk.frameLength > 0 else { break }
            heardSound = heardSound || Self.hasSound(chunk)
            try file.write(from: chunk)
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: copy)
    }

    /// How much an earlier writer left in a file, in seconds.
    static func duration(of url: URL) throws -> TimeInterval {
        try existing(url).map { Double($0.length) / sampleRate } ?? 0
    }

    /// A file that was left before any sound arrived has at most a header, which cannot be opened.
    private static func existing(_ url: URL) throws -> AVAudioFile? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 4_096 else { return nil }
        return try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    private static func create(_ url: URL) throws -> AVAudioFile {
        try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: Self.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
            ],
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
    }

    /// Like `append`, but keeps going after a failure, which `isFailing` then reports.
    public func record(_ buffer: AVAudioPCMBuffer, at time: TimeInterval) {
        do {
            try append(buffer, at: time)
            isFailing = false
        } catch { isFailing = true }
    }

    public func append(_ buffer: AVAudioPCMBuffer, at time: TimeInterval) throws {
        let position = AVAudioFramePosition((time - start) * Self.sampleRate)
        let gap = position - file.length
        if gap < -Self.tolerance { return }
        if gap > Self.tolerance {
            converter = nil
            try writeSilence(gap)
        }
        guard let converted = try convert(buffer), converted.frameLength > 0 else { return }
        heardSound = heardSound || Self.hasSound(converted)
        try file.write(from: converted)
    }

    static func hasSound(_ buffer: AVAudioPCMBuffer) -> Bool {
        guard let samples = buffer.floatChannelData?[0] else { return false }
        return (0..<Int(buffer.frameLength)).contains { abs(samples[$0]) > 0.0001 }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer? {
        // A device that is still connecting can report no sample rate, which has no ratio.
        guard buffer.format.sampleRate > 0 else { return nil }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: file.processingFormat)
            // Microphone arrays report several channels with no layout, which cannot be mixed down.
            if buffer.format.channelCount > 2 { converter?.channelMap = [0] }
        }
        let ratio = Self.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let converter,
            let output = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: capacity)
        else { return nil }

        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        if let failure { throw failure }
        return output
    }

    private func writeSilence(_ frames: AVAudioFramePosition) throws {
        let chunk = AVAudioFrameCount(Self.sampleRate)
        guard
            let silence = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk)
        else { return }
        memset(silence.floatChannelData![0], 0, Int(chunk) * MemoryLayout<Float>.size)
        var remaining = frames
        while remaining > 0 {
            silence.frameLength = AVAudioFrameCount(min(remaining, AVAudioFramePosition(chunk)))
            try file.write(from: silence)
            remaining -= AVAudioFramePosition(silence.frameLength)
        }
    }
}
