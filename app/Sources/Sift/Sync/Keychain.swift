import Foundation
import Security

/// Where the sync token and key are kept.
protocol SecretStore {
    func read(_ name: String) -> Data?
    func write(_ name: String, _ value: Data)
    func delete(_ name: String)
}

/// The login Keychain. Items stay on this Mac and are readable after the first unlock,
/// so a sync can run while the screen is locked.
struct Keychain: SecretStore {
    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "xyz.siftnotes.sync", kSecAttrAccount: name]
    }

    func read(_ name: String) -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            query(name).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary,
            &result)
        return status == errSecSuccess ? result as? Data : nil
    }

    func write(_ name: String, _ value: Data) {
        delete(name)
        let item = query(name).merging([
            kSecValueData: value, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(item as CFDictionary, nil)
    }

    func delete(_ name: String) {
        SecItemDelete(query(name) as CFDictionary)
    }
}

final class MemorySecrets: SecretStore {
    private var items: [String: Data] = [:]
    func read(_ name: String) -> Data? { items[name] }
    func write(_ name: String, _ value: Data) { items[name] = value }
    func delete(_ name: String) { items[name] = nil }
}
