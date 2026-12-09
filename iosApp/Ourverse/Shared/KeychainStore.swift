import Foundation
import Security
import os
import Shared

/// Keychain-backed implementation of the shared `SecureStore` (auth session only).
/// Items are device-only and unavailable until first unlock (never synced to iCloud).
final class KeychainStore: SecureStore {
    private let service: String
    /// Logs only OSStatus codes — never keys' values (spec: no private data in logs).
    private static let log = Logger(subsystem: "com.ourverse.app", category: "keychain")

    init(service: String = Bundle.main.bundleIdentifier ?? "com.ourverse.app") {
        self.service = service
    }

    func get(key: String) -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status != errSecSuccess && status != errSecItemNotFound {
            Self.log.error("keychain read failed: \(status, privacy: .public)")
        }
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func put(key: String, value: String) {
        let data = Data(value.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(baseQuery(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(key)
            add.merge(attributes) { _, new in new }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        if status != errSecSuccess {
            // -34018 (errSecMissingEntitlement) means the build was not signed; see project.yml.
            Self.log.error("keychain write failed: \(status, privacy: .public)")
        }
    }

    func remove(key: String) {
        let status = SecItemDelete(baseQuery(key) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            Self.log.error("keychain delete failed: \(status, privacy: .public)")
        }
    }

    private func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }
}
