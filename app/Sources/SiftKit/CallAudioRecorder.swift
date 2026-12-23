@preconcurrency import AVFoundation
import CoreAudio

/// Records everything the Mac plays, except Sift itself.
final class CallAudioRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "sift.call-audio")
    private let writer: TrackWriter
    private let includesSift: Bool
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private var outputObserver: PropertyObserver?
    private var stopped = false
    private var usedLoudspeaker = false

    init(url: URL, start: TimeInterval, includesSift: Bool = false) throws {
        writer = try TrackWriter(url: url, start: start)
        self.includesSift = includesSift
    }

    var heardSound: Bool { queue.sync { writer.heardSound } }

    func start() throws {
        try queue.sync { try connect() }
        outputObserver = PropertyObserver(
            .system, kAudioHardwarePropertyDefaultOutputDevice, queue: queue
        ) { [weak self] in self?.reconnect(attemptsLeft: 10) }
    }

    /// Returns whether the call was ever played through loudspeakers.
    func stop() -> Bool {
        outputObserver = nil
        return queue.sync {
            stopped = true
            disconnect()
            return usedLoudspeaker
        }
    }

    private func reconnect(attemptsLeft: Int) {
        guard !stopped else { return }
        disconnect()
        do {
            try connect()
        } catch {
            // A device that was just plugged in can take a moment to accept a connection.
            guard attemptsLeft > 0 else { return }
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.reconnect(attemptsLeft: attemptsLeft - 1)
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
                kAudioAggregateDeviceTapAutoStartKey: true,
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
                AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, queue) {
                    [weak self] _, input, time, _, _ in
                    self?.receive(input, at: time.pointee, format: audioFormat)
                }, "listen to the call")
            try check(AudioDeviceStart(device, ioProc), "listen to the call")
        } catch {
            disconnect()
            throw error
        }
    }

    private func receive(
        _ input: UnsafePointer<AudioBufferList>, at time: AudioTimeStamp, format: AVAudioFormat
    ) {
        // A headset's own microphone comes first in the list; the tap is always last.
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let last = buffers.last else { return }
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: last)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: &list) else {
            return
        }
        try? writer.append(buffer, at: AVAudioTime.seconds(forHostTime: time.mHostTime))
    }

    private func disconnect() {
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
