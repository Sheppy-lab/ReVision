import Foundation

/// Keeps the token that lets this headset use the companion on the Mac.
enum Keychain {
    static func read(_ account: String) -> String? {
        var query = query(for: account)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves a value, or removes it when given nil.
    static func write(_ value: String?, to account: String) {
        var query = query(for: account)
        SecItemDelete(query as CFDictionary)
        guard let value else { return }
        query[kSecValueData] = Data(value.utf8)
        // Background copies need the token while the headset is locked.
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess { logger.error("The Keychain didn't take the Mac's token: \(status)") }
    }

    private static func query(for account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "ReVision", kSecAttrAccount: account]
    }
}
