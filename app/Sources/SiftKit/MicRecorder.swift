@preconcurrency import AVFoundation
import CoreAudio

final class MicRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "sift.mic")
    private let writer: TrackWriter
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var inputObserver: PropertyObserver?
    private var attempt = 0
    private var stopped = false

    init(url: URL, start: TimeInterval) throws {
        writer = try TrackWriter(url: url, start: start)
    }

    func start() throws {
        try queue.sync { try connect() }
        inputObserver = PropertyObserver(
            .system, kAudioHardwarePropertyDefaultInputDevice, queue: queue
        ) { [weak self] in self?.reconnect() }
    }

    func stop() {
        inputObserver = nil
        queue.sync {
            stopped = true
            disconnect()
        }
    }

    private func connect() throws {
        // The engine keeps using the old microphone after a change, so each connection gets a new one.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw CoreAudioError(action: "find a microphone", status: -1)
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, time in
            nonisolated(unsafe) let buffer = buffer
            let seconds = AVAudioTime.seconds(forHostTime: time.hostTime)
            self?.queue.async { [weak self] in
                guard let self, !self.stopped else { return }
                try? self.writer.append(buffer, at: seconds)
            }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.async { [weak self] in self?.reconnect() }
        }
    }

    private func reconnect(attemptsLeft: Int = 10) {
        guard !stopped else { return }
        attempt += 1
        let current = attempt
        disconnect()
        do {
            try connect()
        } catch {
            guard attemptsLeft > 0 else { return }
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, self.attempt == current else { return }
                self.reconnect(attemptsLeft: attemptsLeft - 1)
            }
        }
    }

    private func disconnect() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}
