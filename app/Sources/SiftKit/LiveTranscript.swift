@preconcurrency import AVFoundation
import SiftCore
import Speech
import Synchronization

/// Transcribes a call while it is being recorded, by reading the recording as it grows.
///
/// It never touches the recorders, so nothing that goes wrong here can harm the recording.
public struct LiveTranscript: Sendable {
    private let engine: Engine
    private let micURL: URL
    private let callURL: URL

    public init(engine: Engine, recording: Recording) {
        self.engine = engine
        micURL = URL(filePath: recording.micPath)
        callURL = URL(filePath: recording.callPath)
    }

    /// Yields everything said so far each time it changes. Runs until the consumer stops.
    public func lines() -> AsyncThrowingStream<[LiveLine], any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let work = Task {
                let words = WordStore()
                do {
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        group.addTask { try await Self.follow(micURL) { await words.setMic($0) } }
                        group.addTask { try await Self.follow(callURL) { await words.setCall($0) } }
                        group.addTask {
                            var shown = -1
                            while true {
                                let (version, mic, call) = await words.current
                                if version != shown {
                                    shown = version
                                    continuation.yield(engine.liveLines(mic: mic, call: call))
                                }
                                try await Task.sleep(for: .milliseconds(400))
                            }
                        }
                        try await group.waitForAll()
                    }
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    private static func follow(
        _ url: URL, update: @escaping @Sendable ([Word]) async -> Void
    ) async throws {
        let transcriber = try await Transcriber.makeTranscriber(reporting: [.volatileResults])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let progress = Progress()
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    var settled: [Word] = []
                    var draftStart: Double?
                    for try await result in transcriber.results {
                        if result.isFinal {
                            settled += Transcriber.words(of: result.text)
                            draftStart = nil
                            await update(settled)
                        } else {
                            // A draft claims to start where the last sentence ended, however long
                            // ago that was, so it is placed where it was first heard instead.
                            let heard = progress.seconds.withLock { $0 } - 2
                            let start = draftStart ?? max(heard, result.range.start.seconds)
                            draftStart = start
                            let draft = Word(
                                text: String(result.text.characters), start: start,
                                end: max(start, result.range.end.seconds))
                            await update(settled + [draft])
                        }
                    }
                }
                let (input, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
                try await analyzer.start(inputSequence: input)
                group.addTask {
                    defer { feed.finish() }
                    try await read(url, as: format, into: feed, progress: progress)
                }
                try await group.waitForAll()
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private static func read(
        _ url: URL, as format: AVAudioFormat?, into feed: AsyncStream<AnalyzerInput>.Continuation,
        progress: Progress
    ) async throws {
        var position: AVAudioFramePosition = 0
        while true {
            // An open file keeps reporting the length it had when it was opened.
            if let file = try? AVAudioFile(forReading: url), file.length > position {
                let converter = format.flatMap { AVAudioConverter(from: file.processingFormat, to: $0) }
                file.framePosition = position
                while position < file.length {
                    let count = AVAudioFrameCount(min(file.length - position, 16_000))
                    guard let format, let converter,
                        let buffer = AVAudioPCMBuffer(
                            pcmFormat: file.processingFormat, frameCapacity: count)
                    else { throw Transcriber.Unavailable() }
                    try file.read(into: buffer, frameCount: count)
                    guard buffer.frameLength > 0 else { break }
                    position += AVAudioFramePosition(buffer.frameLength)
                    feed.yield(AnalyzerInput(buffer: try convert(buffer, with: converter, to: format)))
                    let seconds = Double(position) / file.processingFormat.sampleRate
                    progress.seconds.withLock { $0 = seconds }
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    private static func convert(
        _ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat
    ) throws -> AVAudioPCMBuffer {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw Transcriber.Unavailable()
        }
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
}

/// How much of a track has been read, in seconds.
private final class Progress: Sendable {
    let seconds = Mutex(0.0)
}

private actor WordStore {
    private var version = 0
    private var mic: [Word] = []
    private var call: [Word] = []

    var current: (Int, [Word], [Word]) { (version, mic, call) }

    func setMic(_ words: [Word]) {
        mic = words
        version += 1
    }

    func setCall(_ words: [Word]) {
        call = words
        version += 1
    }
}
