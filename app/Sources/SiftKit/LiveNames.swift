import SiftCore
import Synchronization

/// What is known so far about who is on a call, kept for as long as it lasts.
public final class LiveNames: Sendable {
    struct State {
        var version = 0
        var presence: [Presence] = []
        var seen: Set<String> = []
        var names: [VoiceName] = []
        var nextAsk = ContinuousClock.now + .seconds(20)
        var wait = Duration.seconds(60)
    }

    private let engine: Engine
    private let recording: Recording
    private let elapsed: @Sendable () -> Double
    private let state: Mutex<State>

    /// `elapsed` tells how far into the recording it is, in seconds.
    public init(engine: Engine, recording: Recording, elapsed: @escaping @Sendable () -> Double) {
        self.engine = engine
        self.recording = recording
        self.elapsed = elapsed
        // A recording carried on after a crash already has some, and saving replaces all of it.
        state = Mutex(
            State(
                presence: (try? engine.presence(id: recording.id)) ?? [],
                seen: Set(engine.seen(id: recording.id))))
    }

    var current: State { state.withLock { $0 } }

    /// Looks up who was invited, and in Zoom keeps track of who is there and who is unmuted. Runs until canceled.
    @concurrent
    public func follow() async {
        async let event: Void = findEvent()
        if recording.app == "Zoom" {
            let owner = engine.ownerName()
            repeat {
                let sighting = await ZoomPeople.look(owner: owner)
                note(sighting?.unmuted, at: elapsed())
                note(names: sighting?.names ?? [])
            } while (try? await Task.sleep(for: .milliseconds(500))) != nil
        }
        await event
    }

    @concurrent
    private func findEvent() async { try? engine.findEvent(id: recording.id) }

    func note(_ unmuted: [String]?, at time: Double) {
        let changed: [Presence]? = state.withLock {
            guard $0.presence.last.map({ $0.unmuted != unmuted }) ?? (unmuted != nil) else { return nil }
            $0.presence.append(Presence(start: time, unmuted: unmuted))
            $0.version += 1
            return $0.presence
        }
        if let changed { try? engine.savePresence(id: recording.id, presence: changed) }
    }

    func note(names: [String]) {
        let changed: Set<String>? = state.withLock {
            guard !$0.seen.isSuperset(of: names) else { return nil }
            $0.seen.formUnion(names)
            return $0.seen
        }
        if let changed { try? engine.saveSeen(id: recording.id, names: changed.sorted()) }
    }

    var isDueToAsk: Bool { current.nextAsk <= .now }

    /// Names the voices nobody has named yet. Asks less often while nothing new turns up.
    @concurrent
    func ask(mic: [Word], call: [Word], turns: [Turn]) async {
        // Set before asking, because reopening the transcript can start a second round meanwhile.
        state.withLock { $0.nextAsk = .now + $0.wait }
        let known = current
        let clues = Clues(turns: turns, presence: known.presence, names: known.names)
        let names = try? engine.nameVoices(
            id: recording.id, mic: mic, call: call, clues: clues)
        state.withLock {
            let isProgress = names.map { $0 != known.names } ?? false
            $0.wait = isProgress ? .seconds(60) : min($0.wait + .seconds(60), .seconds(180))
            $0.nextAsk = .now + $0.wait
            guard isProgress, let names else { return }
            $0.names = names
            $0.version += 1
        }
    }
}
