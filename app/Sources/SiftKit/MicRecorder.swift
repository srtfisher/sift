@preconcurrency import AVFoundation
import CoreAudio

/// Records the default microphone.
///
/// Opening a Bluetooth headset's microphone changes the sample rate of the whole headset. AVAudioEngine
/// stops when that happens, which closes the microphone and changes the rate back, so restarting it
/// never settles and cuts out the call. Reading the device directly keeps it open throughout.
final class MicRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "sift.mic")
    // Core Audio waits for its callback while stopping, so stopping from this queue would deadlock.
    private let callback = DispatchQueue(label: "sift.mic.callback", qos: .userInteractive)
    private let writer: TrackWriter
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    /// Only used on the callback queue.
    private var format: AVAudioFormat?
    private var formatObserver: PropertyObserver?
    private var inputObserver: PropertyObserver?
    private var attempt = 0
    private var stopped = false
    private var failedAttempts = 0

    init(url: URL, start: TimeInterval) throws {
        writer = try TrackWriter(url: url, start: start)
    }

    func start() throws {
        try queue.sync { try connect() }
        inputObserver = PropertyObserver(
            .system, kAudioHardwarePropertyDefaultInputDevice, queue: queue
        ) { [weak self] in
            guard let self, AudioObjectID.defaultInput != self.device else { return }
            self.reconnect()
        }
    }

    var problem: RecordingProblem? {
        queue.sync {
            if failedAttempts >= RecordingProblem.attempts { return .microphone }
            return writer.isFailing ? .notSaving : nil
        }
    }

    func stop() {
        inputObserver = nil
        queue.sync {
            stopped = true
            disconnect()
        }
    }

    private func connect() throws {
        guard let input = AudioObjectID.defaultInput, let format = input.inputFormat else {
            throw CoreAudioError(action: "find a microphone", status: -1)
        }
        device = input
        callback.sync { self.format = format }
        formatObserver = PropertyObserver(
            input, kAudioDevicePropertyStreamFormat, scope: kAudioObjectPropertyScopeInput,
            queue: callback
        ) { [weak self] in self?.format = input.inputFormat }
        do {
            try check(
                AudioDeviceCreateIOProcIDWithBlock(&ioProc, input, callback) {
                    [weak self] _, input, time, _, _ in
                    self?.receive(input, at: time.pointee)
                }, "use the microphone")
            try check(AudioDeviceStart(input, ioProc), "use the microphone")
        } catch {
            disconnect()
            throw error
        }
    }

    private func receive(_ input: UnsafePointer<AudioBufferList>, at time: AudioTimeStamp) {
        guard let format, input.pointee.mNumberBuffers > 0,
            let copy = AVAudioPCMBuffer.copy(input.pointee.mBuffers, format: format)
        else { return }
        let seconds = AVAudioTime.seconds(forHostTime: time.mHostTime)
        nonisolated(unsafe) let buffer = copy
        queue.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.writer.record(buffer, at: seconds)
        }
    }

    private func reconnect() {
        guard !stopped else { return }
        attempt += 1
        let current = attempt
        disconnect()
        do {
            try connect()
            failedAttempts = 0
        } catch {
            // A device that was just plugged in can take a moment to accept a connection.
            failedAttempts += 1
            let wait = failedAttempts < RecordingProblem.attempts ? 1.0 : 5
            queue.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.attempt == current else { return }
                self.reconnect()
            }
        }
    }

    private func disconnect() {
        formatObserver = nil
        if let ioProc {
            AudioDeviceStop(device, ioProc)
            AudioDeviceDestroyIOProcID(device, ioProc)
        }
        ioProc = nil
        device = AudioObjectID(kAudioObjectUnknown)
    }
}

extension AVAudioPCMBuffer {
    /// Copies sound out of a Core Audio callback, whose memory is reused once it returns.
    static func copy(_ source: AudioBuffer, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let bytesPerFrame = format.streamDescription.pointee.mBytesPerFrame
        // Just after a headset changes mode, the sound and the format can briefly disagree.
        guard let data = source.mData, bytesPerFrame > 0,
            source.mNumberChannels == format.channelCount,
            let copy = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: source.mDataByteSize / bytesPerFrame)
        else { return nil }
        copy.frameLength = copy.frameCapacity
        memcpy(
            copy.mutableAudioBufferList.pointee.mBuffers.mData, data,
            Int(copy.frameLength * bytesPerFrame))
        return copy
    }
}

extension AudioObjectID {
    static var defaultInput: AudioObjectID? {
        system.value(kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0))
            .flatMap { $0 == 0 ? nil : $0 }
    }

    /// The format of this device's first microphone stream.
    var inputFormat: AVAudioFormat? {
        value(
            kAudioDevicePropertyStreamFormat, AudioStreamBasicDescription(),
            scope: kAudioObjectPropertyScopeInput
        ).flatMap(AVAudioFormat.init(microphone:))
    }
}

extension AVAudioFormat {
    convenience init?(microphone description: AudioStreamBasicDescription) {
        guard description.mSampleRate > 0, description.mChannelsPerFrame > 0 else { return nil }
        var description = description
        // More than two channels is refused without a layout, and microphone arrays don't have one.
        let layout = AVAudioChannelLayout(
            layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | description.mChannelsPerFrame)
        self.init(
            streamDescription: &description,
            channelLayout: description.mChannelsPerFrame > 2 ? layout : nil)
    }
}
