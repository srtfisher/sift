import Foundation

/// Takes a finished recording the rest of the way to notes, picking up wherever it stopped.
/// Only `writeNotes` needs the internet.
public struct NotesPipeline: Sendable {
    private let engine: Engine

    public init(engine: Engine) {
        self.engine = engine
    }

    public func run(_ recording: Recording) async throws -> Recording {
        try await writeNotes(transcribe(recording))
    }

    /// Also looks for the recording's calendar event meanwhile, if asked, so that writing the notes
    /// doesn't have to wait for it.
    @concurrent
    public func transcribe(
        _ recording: Recording, findingEvent: Bool = false
    ) async throws -> Recording {
        var recording = recording
        if recording.stage == .recorded {
            if findingEvent {
                let id = recording.id
                DispatchQueue.global(qos: .utility).async { [engine] in
                    try? engine.findEvent(id: id)
                }
            }
            let micURL = URL(filePath: recording.micPath)
            async let mic = Transcriber.words(in: micURL)
            let callURL = URL(filePath: recording.callPath)
            // Without speaker separation the notes are still useful, with one "Them".
            async let turns = try? Transcriber.turns(in: callURL)
            let call = try await Transcriber.words(in: callURL)
            recording = try engine.saveTranscript(
                id: recording.id, mic: await mic, call: call, turns: await turns ?? [])
        }
        return recording
    }

    @concurrent
    public func writeNotes(_ recording: Recording) async throws -> Recording {
        recording.stage == .transcribed ? try engine.writeNotes(id: recording.id) : recording
    }
}
