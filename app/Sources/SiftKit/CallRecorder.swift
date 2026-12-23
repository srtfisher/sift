@preconcurrency import AVFoundation

/// Records both sides of a call to two files that share one timeline.
public final class CallRecorder: Sendable {
    private let mic: MicRecorder
    private let call: CallAudioRecorder

    public init(micURL: URL, callURL: URL) throws {
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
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

    public var hasHeardCall: Bool { call.heardSound }

    /// Returns whether the call was ever played through loudspeakers.
    public func stop() -> Bool {
        mic.stop()
        return call.stop()
    }
}
