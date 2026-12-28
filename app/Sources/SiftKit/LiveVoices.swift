import AVFoundation
import FluidAudio
import SiftCore

/// Tells the voices on a call apart while it is being recorded. Everything runs on this Mac.
enum LiveVoices {
    /// Hands over every turn so far each time there are more. Runs until canceled.
    static func follow(_ url: URL, update: ([Turn]) async -> Void) async throws {
        let diarizer = try await load()
        var turns: [Turn] = []
        try await RecordingTail.read(url) { buffer, _ in
            guard let samples = buffer.floatChannelData?[0] else { return }
            let said = try diarizer.process(
                samples: UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)),
                sourceSampleRate: buffer.format.sampleRate)
            guard let new = said?.finalizedSegments, !new.isEmpty else { return }
            turns += new.map {
                Turn(
                    speaker: String($0.speakerIndex), start: Double($0.startTime),
                    end: Double($0.endTime))
            }
            await update(turns)
        }
    }

    static func prepare() async throws { _ = try await load() }

    private static func load() async throws -> any Diarizer {
        let diarizer = SortformerDiarizer(config: .default)
        diarizer.initialize(models: try await SortformerModels.loadFromHuggingFace(config: .default))
        return diarizer
    }
}
