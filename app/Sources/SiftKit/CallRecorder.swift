@preconcurrency import AVFoundation

/// Why part of a call isn't being recorded.
public enum RecordingProblem: Sendable {
    case notSaving, microphone, callAudio

    /// How many times to try a device again before saying so.
    static let attempts = 10
}

/// Records both sides of a call to two files that share one timeline.
public final class CallRecorder: Sendable {
    private let mic: MicRecorder
    private let call: CallAudioRecorder
    private let started: TimeInterval

    public init(micURL: URL, callURL: URL) throws {
        let now = Self.now
        started = now
        mic = try MicRecorder(url: micURL, start: now)
        call = try CallAudioRecorder(url: callURL, start: now)
    }

    public func start() throws {
        try call.start()
        do {
            try mic.start()
        } catch {
            _ = call.stop()
            throw error
        }
    }

    private static var now: TimeInterval { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    /// How far into the recording it is, in seconds.
    public var elapsed: TimeInterval { Self.now - started }

    /// Waits for a device that is still connecting, so this stays off the main thread.
    @concurrent
    public func problem() async -> RecordingProblem? { mic.problem ?? call.problem }

    public var hasHeardCall: Bool { call.heardSound }

    /// Returns whether the call was ever played through loudspeakers.
    public func stop() -> Bool {
        mic.stop()
        return call.stop()
    }
}
