import AppKit
@preconcurrency import AVFoundation

public enum Permissions {
    public static var microphone: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    public static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Plays a soft chime and checks that Sift can hear it. macOS has no way to ask whether the
    /// permission was granted, and hands over silence when it was not. Nothing is written to disk.
    public static func canHearCallAudio(waitingUpTo limit: Duration = .seconds(3)) async -> Bool {
        let recorder = CallAudioRecorder()
        guard (try? recorder.start()) != nil else { return false }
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

    public enum BrowserAccess: Sendable { case allowed, denied, notAsked, notRunning }

    /// Whether Sift may read this browser's tabs. Asking waits until the question is answered.
    @concurrent
    public static func browserAccess(_ bundleID: String, asking: Bool) async -> BrowserAccess {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        let status = AEDeterminePermissionToAutomateTarget(
            target.aeDesc, typeWildCard, typeWildCard, asking)
        return switch Int(status) {
        case Int(noErr): .allowed
        case Int(errAEEventNotPermitted): .denied
        case Int(procNotFound): .notRunning
        default: .notAsked
        }
    }
}
