import AppKit
import CoreAudio
@_exported import SiftCore

public enum ProcessMonitor {
    /// The apps using the microphone or playing sound right now. Core Audio can take a tenth of a
    /// second to answer, so this stays off the main thread.
    @concurrent
    public static func snapshot() async -> [AudioProcess] {
        AudioObjectID.system.objects(kAudioHardwarePropertyProcessObjectList).compactMap { id in
            guard id.value(kAudioProcessPropertyIsRunning, UInt32(0)) != 0 else { return nil }
            let input = id.value(kAudioProcessPropertyIsRunningInput, UInt32(0)) == 1
            let output = id.value(kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1
            guard input || output, let bundleID = id.string(kAudioProcessPropertyBundleID) else {
                return nil
            }
            return AudioProcess(bundleId: bundleID, input: input, output: output)
        }
    }
}

public actor TabReader {
    public enum Failure: Error { case notAllowed, unavailable }

    public init() {}

    public func urls(in bundleID: String) throws(Failure) -> [String] {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        else { return [] }
        let source = """
            with timeout of 3 seconds
                tell application id "\(bundleID)" to get URL of tabs of windows
            end timeout
            """
        var failure: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&failure),
            failure == nil
        else {
            let code = failure?[NSAppleScript.errorNumber] as? Int
            throw code == Int(errAEEventNotPermitted) ? .notAllowed : .unavailable
        }
        return strings(in: result)
    }

    private func strings(in value: NSAppleEventDescriptor) -> [String] {
        guard value.descriptorType == typeAEList else { return [value.stringValue].compactMap(\.self) }
        guard value.numberOfItems > 0 else { return [] }
        return (1...value.numberOfItems).flatMap { value.atIndex($0).map(strings) ?? [] }
    }
}
