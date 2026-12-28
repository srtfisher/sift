import CoreAudio
import Foundation

public struct CoreAudioError: LocalizedError {
    let action: String
    let status: OSStatus
    public var errorDescription: String? { "Could not \(action) (Core Audio error \(status))." }
}

func check(_ status: OSStatus, _ action: String) throws {
    guard status == noErr else { throw CoreAudioError(action: action, status: status) }
}

extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func value<T>(
        _ selector: AudioObjectPropertySelector,
        _ initial: T,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> T? {
        var address = Self.address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(self, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(self, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = Self.address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr else {
            return []
        }
        var ids = [AudioObjectID](
            repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &ids) == noErr else {
            return []
        }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static var defaultOutput: AudioObjectID? {
        system.value(kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
            .flatMap { $0 == 0 ? nil : $0 }
    }

    /// Whether this output plays into the room, where the microphone could pick it up.
    var isLoudspeaker: Bool {
        let transport = value(kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return false
        case kAudioDeviceTransportTypeBuiltIn:
            let source = value(
                kAudioDevicePropertyDataSource, UInt32(0), scope: kAudioObjectPropertyScopeOutput)
            return source != 0x6864_706E  // 'hdpn', the headphone jack
        default:
            return true
        }
    }
}

/// Runs a handler whenever a Core Audio property changes, until it is released.
///
/// Swift wraps the closure in a new block on every call, so Core Audio cannot match it to remove it,
/// though it reports success. The listener stays, and does nothing once this is gone.
final class PropertyObserver: @unchecked Sendable {
    private let handler: @Sendable () -> Void

    init(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, queue: DispatchQueue,
        handler: @escaping @Sendable () -> Void
    ) {
        self.handler = handler
        var address = AudioObjectID.address(selector, scope)
        AudioObjectAddPropertyListenerBlock(object, &address, queue) { [weak self] _, _ in
            self?.handler()
        }
    }
}
