@preconcurrency import AVFoundation
import FluidAudio
import SiftCore
import Speech

public enum Transcriber {
    public struct Unavailable: LocalizedError {
        public var errorDescription: String? {
            "Transcription is not available on this Mac for your language."
        }
    }

    /// Downloads Apple's speech model and the speaker model if they are missing.
    public static func prepare(
        downloading: @Sendable (Progress) async -> Void = { _ in }
    ) async throws {
        let transcriber = try await makeTranscriber()
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber])
        {
            await downloading(download.progress)
            try await download.downloadAndInstall()
        }
        try await OfflineDiarizerManager(config: .init()).prepareModels()
        try await LiveVoices.prepare()
    }

    public static func words(in url: URL) async throws -> [Word] {
        // A recording that ended before any sound arrived has a header and nothing else.
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 4_096 else { return [] }
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0 else { return [] }
        let transcriber = try await makeTranscriber()
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber])
        {
            try await download.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let words = collect(transcriber)
        do {
            if let end = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            _ = try? await words
            throw error
        }
        return try await words
    }

    public static func turns(in url: URL) async throws -> [Turn] {
        let diarizer = OfflineDiarizerManager(config: .init())
        try await diarizer.prepareModels()
        return try await diarizer.process(url).segments.map {
            Turn(
                speaker: $0.speakerId, start: Double($0.startTimeSeconds),
                end: Double($0.endTimeSeconds))
        }
    }

    static func makeTranscriber(
        reporting: Set<SpeechTranscriber.ReportingOption> = []
    ) async throws -> SpeechTranscriber {
        var locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
        if locale == nil {
            locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
        }
        guard SpeechTranscriber.isAvailable, let locale else { throw Unavailable() }
        return SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: reporting,
            attributeOptions: [.audioTimeRange])
    }

    static func words(of text: AttributedString) -> [Word] {
        text.runs.compactMap { run in
            run.audioTimeRange.map {
                Word(
                    text: String(text[run.range].characters), start: $0.start.seconds,
                    end: $0.end.seconds)
            }
        }
    }

    private static func collect(_ transcriber: SpeechTranscriber) async throws -> [Word] {
        var words: [Word] = []
        for try await result in transcriber.results {
            words += Self.words(of: result.text)
        }
        return words
    }
}
