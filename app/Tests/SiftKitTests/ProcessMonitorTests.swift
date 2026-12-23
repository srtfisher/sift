import CoreAudio
import Foundation
import Testing

@testable import SiftKit

/// Needs a Mac with working sound, so it runs only with SIFT_E2E=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIFT_E2E"] != nil))
struct ProcessMonitorTests {
    @Test func seesAProcessStartAndStopPlaying() async throws {
        let player = try Process.run(
            URL(filePath: "/usr/bin/afplay"),
            arguments: ["-v", "0", "-t", "4", "/System/Library/Sounds/Submarine.aiff"])
        defer { player.terminate() }
        func isPlaying() -> Bool? {
            AudioObjectID.system.objects(kAudioHardwarePropertyProcessObjectList)
                .first { $0.value(kAudioProcessPropertyPID, pid_t(0)) == player.processIdentifier }
                .map { $0.value(kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 }
        }
        var heard = false
        for _ in 0..<30 where !heard {
            try await Task.sleep(for: .milliseconds(50))
            heard = isPlaying() == true
        }
        #expect(heard)
        player.waitUntilExit()
        try await Task.sleep(for: .milliseconds(500))
        #expect(isPlaying() != true)

        let named = AudioObjectID.system.objects(kAudioHardwarePropertyProcessObjectList)
            .compactMap { $0.string(kAudioProcessPropertyBundleID) }.filter { !$0.isEmpty }
        print("SEEN \(named.sorted())")
        #expect(!named.isEmpty)
        #expect(AudioObjectID.defaultOutput?.string(kAudioDevicePropertyDeviceUID) != nil)
    }
}
