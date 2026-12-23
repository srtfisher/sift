import Foundation

/// Takes a finished recording the rest of the way to notes, picking up wherever it stopped.
public struct NotesPipeline: Sendable {
    private let engine: Engine

    public init(engine: Engine) {
        self.engine = engine
    }

    @concurrent
    public func run(_ recording: Recording) async throws -> Recording {
        var recording = recording
        if recording.stage == .recorded {
            let micURL = URL(filePath: recording.micPath)
            async let mic = Transcriber.words(in: micURL)
            let callURL = URL(filePath: recording.callPath)
            let call = try await Transcriber.words(in: callURL)
            // Without speaker separation the notes are still useful, with one "Them".
            let turns = call.isEmpty ? [] : (try? await Transcriber.turns(in: callURL)) ?? []
            recording = try engine.saveTranscript(
                id: recording.id, mic: await mic, call: call, turns: turns)
        }
        if recording.stage == .transcribed {
            recording = try engine.writeNotes(id: recording.id)
        }
        return recording
    }
}
