import SiftKit
import SwiftUI

/// The call being recorded right now: what the owner types, and what has been said so far.
@Observable
final class LiveModel {
    let recording: Recording
    private(set) var lines: [LiveLine] = []
    private(set) var jottings: String
    private(set) var hasTranscriptProblem = false
    private(set) var savingProblem: String?

    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var hasUnsavedText = false
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private let names: LiveNames
    @ObservationIgnored private var following: Task<Void, Never>?

    init(
        engine: Engine, recording: Recording, elapsed: @escaping @Sendable () -> Double = { 0 }
    ) {
        self.engine = engine
        self.recording = recording
        names = LiveNames(engine: engine, recording: recording, elapsed: elapsed)
        jottings = (try? engine.jottings(id: recording.id)) ?? ""
    }

    /// Runs for the whole call, even while the transcript is hidden, because names worked out early
    /// apply to everything said later.
    func followPeople() { following = Task { [names] in await names.follow() } }

    func end() {
        following?.cancel()
        saveNow()
    }

    func edit(_ text: String) {
        jottings = text
        hasUnsavedText = true
        saving?.cancel()
        saving = Task {
            guard (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            saveNow()
        }
    }

    func saveNow() {
        saving?.cancel()
        guard hasUnsavedText else { return }
        do {
            try engine.saveJottings(id: recording.id, text: jottings)
            hasUnsavedText = false
            savingProblem = nil
        } catch { savingProblem = error.localizedDescription }
    }

    /// Runs only while the transcript is on screen, because it keeps the speech model busy.
    func followTranscript() async {
        hasTranscriptProblem = false
        do {
            for try await latest in LiveTranscript(engine: engine, recording: recording, names: names).lines() {
                show(latest)
            }
        } catch { hasTranscriptProblem = true }
    }

    /// Reopening the transcript starts again from the beginning, so what was already on screen
    /// stays until the new text has caught up with it.
    func show(_ latest: [LiveLine]) {
        guard let new = latest.last else { return }
        if let old = lines.last, new.start < old.start - 5 { return }
        lines = latest
    }
}
