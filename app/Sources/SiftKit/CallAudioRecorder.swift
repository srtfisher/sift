@preconcurrency import AVFoundation
import CoreAudio

/// Records everything the Mac plays, except Sift itself.
final class CallAudioRecorder: @unchecked Sendable {
    private let control = DispatchQueue(label: "sift.call-audio.control")
    // Core Audio waits for its callback while stopping, so stopping from this queue would deadlock.
    private let callback = DispatchQueue(label: "sift.call-audio.callback", qos: .userInteractive)
    private let writing = DispatchQueue(label: "sift.call-audio.writing")
    private let writer: TrackWriter?
    private var heardWithoutWriting = false
    private let includesSift: Bool
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private var outputObserver: PropertyObserver?
    private var formatObservers: [PropertyObserver] = []
    private var attempt = 0
    private var stopped = false
    private var usedLoudspeaker = false
    private var failedAttempts = 0

    init(url: URL, start: TimeInterval) throws {
        writer = try TrackWriter(url: url, start: start)
        includesSift = false
    }

    /// Only notices whether there is any sound, Sift's own included. Keeps none of it.
    init() {
        writer = nil
        includesSift = true
    }

    var heardSound: Bool { writing.sync { writer?.heardSound ?? heardWithoutWriting } }

    var problem: RecordingProblem? {
        if control.sync(execute: { failedAttempts >= RecordingProblem.attempts }) { return .callAudio }
        return writing.sync { writer?.isFailing == true } ? .notSaving : nil
    }

    func start() throws {
        try control.sync { try connect() }
        outputObserver = PropertyObserver(
            .system, kAudioHardwarePropertyDefaultOutputDevice, queue: control
        ) { [weak self] in self?.reconnect() }
    }

    /// Returns whether the call was ever played through loudspeakers.
    func stop() -> Bool {
        outputObserver = nil
        let usedLoudspeaker = control.sync {
            stopped = true
            disconnect()
            return self.usedLoudspeaker
        }
        writing.sync {}
        return usedLoudspeaker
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
            control.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.attempt == current else { return }
                self.reconnect()
            }
        }
    }

    private func connect() throws {
        guard let output = AudioObjectID.defaultOutput,
            let outputUID = output.string(kAudioDevicePropertyDeviceUID)
        else { throw CoreAudioError(action: "find the sound output", status: -1) }
        usedLoudspeaker = usedLoudspeaker || output.isLoudspeaker

        let description = CATapDescription(
            monoGlobalTapButExcludeProcesses: includesSift ? [] : ownProcess())
        description.name = "Sift"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        do {
            try check(AudioHardwareCreateProcessTap(description, &tap), "listen to the call")
            guard var format = tap.value(kAudioTapPropertyFormat, AudioStreamBasicDescription()),
                let audioFormat = AVAudioFormat(streamDescription: &format)
            else { throw CoreAudioError(action: "read the call's audio format", status: -1) }

            let settings: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Sift",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [
                    [
                        kAudioSubTapDriftCompensationKey: true,
                        kAudioSubTapUIDKey: description.uuid.uuidString,
                    ]
                ],
            ]
            try check(
                AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device),
                "listen to the call")
            try check(
                AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, callback) {
                    [weak self] _, input, time, _, _ in
                    self?.receive(input, at: time.pointee, format: audioFormat)
                }, "listen to the call")
            try check(AudioDeviceStart(device, ioProc), "listen to the call")
            watchFormat(output: output, rate: format.mSampleRate)
        } catch {
            disconnect()
            throw error
        }
    }

    /// Starting a microphone can switch a headset to a lower sample rate without changing device.
    private func watchFormat(output: AudioObjectID, rate: Double) {
        let tap = tap
        let outputRate = output.value(kAudioDevicePropertyNominalSampleRate, 0.0)
        let changed: @Sendable () -> Void = { [weak self] in
            let now = tap.value(kAudioTapPropertyFormat, AudioStreamBasicDescription())
            guard now?.mSampleRate != rate
                || output.value(kAudioDevicePropertyNominalSampleRate, 0.0) != outputRate
            else { return }
            self?.reconnect()
        }
        formatObservers = [
            PropertyObserver(tap, kAudioTapPropertyFormat, queue: control, handler: changed),
            PropertyObserver(
                output, kAudioDevicePropertyNominalSampleRate, queue: control, handler: changed),
        ]
    }

    private func receive(
        _ input: UnsafePointer<AudioBufferList>, at time: AudioTimeStamp, format: AVAudioFormat
    ) {
        // A headset's own microphone comes first in the list; the tap is always last.
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let last = buffers.last else { return }
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: last)
        guard let borrowed = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: &list),
            let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: borrowed.frameLength),
            let source = last.mData
        else { return }
        copy.frameLength = borrowed.frameLength
        let target = copy.mutableAudioBufferList.pointee.mBuffers
        memcpy(target.mData, source, Int(min(target.mDataByteSize, last.mDataByteSize)))
        let seconds = AVAudioTime.seconds(forHostTime: time.mHostTime)
        nonisolated(unsafe) let buffer = copy
        writing.async { [self] in
            if let writer {
                writer.record(buffer, at: seconds)
            } else {
                heardWithoutWriting = heardWithoutWriting || TrackWriter.hasSound(buffer)
            }
        }
    }

    private func disconnect() {
        formatObservers = []
        if device != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(device, ioProc)
                AudioDeviceDestroyIOProcID(device, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        ioProc = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func ownProcess() -> [AudioObjectID] {
        let pid = getpid()
        return AudioObjectID.system.objects(kAudioHardwarePropertyProcessObjectList)
            .filter { $0.value(kAudioProcessPropertyPID, pid_t(0)) == pid }
    }
}
