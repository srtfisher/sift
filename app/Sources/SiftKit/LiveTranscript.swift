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
    private let names: LiveNames

    public init(engine: Engine, recording: Recording, names: LiveNames) {
        self.engine = engine
        self.names = names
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
                            // Without this the transcript is still useful, with one "Them".
                            do {
                                try await LiveVoices.follow(callURL) { await words.setTurns($0) }
                            } catch { try Task.checkCancellation() }
                        }
                        group.addTask { try await askForNames(words) }
                        group.addTask {
                            var shown = (-1, -1)
                            while true {
                                let said = await words.current
                                let known = names.current
                                if (said.version, known.version) != shown {
                                    shown = (said.version, known.version)
                                    let clues = Clues(
                                        turns: said.turns, presence: known.presence, names: known.names)
                                    continuation.yield(
                                        engine.liveLines(mic: said.mic, call: said.call, clues: clues))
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

    private func askForNames(_ words: WordStore) async throws {
        var askedAbout = 0
        while true {
            try await Task.sleep(for: .seconds(5))
            let said = await words.current
            guard said.call.count > askedAbout, names.isDueToAsk else { continue }
            askedAbout = said.call.count
            await names.ask(mic: said.mic, call: said.call, turns: said.turns)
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
                    var converter: AVAudioConverter?
                    try await RecordingTail.read(url) { buffer, seconds in
                        guard let format else { throw Transcriber.Unavailable() }
                        if converter == nil { converter = AVAudioConverter(from: buffer.format, to: format) }
                        guard let converter else { throw Transcriber.Unavailable() }
                        feed.yield(AnalyzerInput(buffer: try convert(buffer, with: converter, to: format)))
                        progress.seconds.withLock { $0 = seconds }
                    }
                }
                try await group.waitForAll()
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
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

enum RecordingTail {
    /// Hands over a recording a second at a time as it grows, with how far in each piece ends.
    static func read(
        _ url: URL, handler: (AVAudioPCMBuffer, _ seconds: Double) async throws -> Void
    ) async throws {
        var position: AVAudioFramePosition = 0
        while true {
            // An open file keeps reporting the length it had when it was opened.
            if let file = try? AVAudioFile(forReading: url), file.length > position {
                file.framePosition = position
                while position < file.length {
                    let count = AVAudioFrameCount(min(file.length - position, 16_000))
                    guard let buffer = AVAudioPCMBuffer(
                        pcmFormat: file.processingFormat, frameCapacity: count)
                    else { throw Transcriber.Unavailable() }
                    try file.read(into: buffer, frameCount: count)
                    guard buffer.frameLength > 0 else { break }
                    position += AVAudioFramePosition(buffer.frameLength)
                    try await handler(buffer, Double(position) / file.processingFormat.sampleRate)
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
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
    private var turns: [Turn] = []

    var current: (version: Int, mic: [Word], call: [Word], turns: [Turn]) {
        (version, mic, call, turns)
    }

    func setTurns(_ turns: [Turn]) {
        self.turns = turns
        version += 1
    }

    func setMic(_ words: [Word]) {
        mic = words
        version += 1
    }

    func setCall(_ words: [Word]) {
        call = words
        version += 1
    }
}
