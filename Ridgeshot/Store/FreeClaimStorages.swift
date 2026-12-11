import Foundation
import Security
import RidgeshotCore

/// The free pick in the keychain: survives deleting and reinstalling the app.
struct KeychainFreeClaim: FreeClaimStorage {
    private static let service = "com.blainemiller.ridgeshot.freepack"
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: "claim"]
    }

    func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ slug: String) {
        let data = Data(slug.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

/// The free pick in iCloud key-value storage: follows the player to their
/// other devices. A no-op where iCloud is off.
struct CloudFreeClaim: FreeClaimStorage {
    private static let key = "ridgeshot.freePack"
    func read() -> String? { NSUbiquitousKeyValueStore.default.string(forKey: Self.key) }
    func write(_ slug: String) {
        NSUbiquitousKeyValueStore.default.set(slug, forKey: Self.key)
        NSUbiquitousKeyValueStore.default.synchronize()
    }
}
