@preconcurrency import AVFoundation

public enum Permissions {
    public static var microphone: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    public static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Plays a soft chime and checks that Sift can hear it. macOS has no way to ask whether the
    /// permission was granted, and hands over silence when it was not.
    public static func canHearCallAudio(waitingUpTo limit: Duration = .seconds(3)) async -> Bool {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        guard let recorder = try? CallAudioRecorder(url: url, start: now, includesSift: true),
            (try? recorder.start()) != nil
        else { return false }
        defer { _ = recorder.stop() }

        let chime = try? AVAudioPlayer(
            contentsOf: URL(filePath: "/System/Library/Sounds/Glass.aiff"))
        chime?.volume = 0.3
        chime?.numberOfLoops = -1
        chime?.play()
        defer { chime?.stop() }
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if recorder.heardSound { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}
