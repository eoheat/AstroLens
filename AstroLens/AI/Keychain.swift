import Foundation
import Security

/// Tiny wrapper over the Security framework for storing the Claude API key.
///
/// Owned by the AI module. Stores a single generic-password item keyed by a
/// service + account string. Intentionally minimal — read, write, delete — and
/// never logs or returns the key anywhere except the explicit `read` call.
enum Keychain {

    /// Default service identifier for the Claude API key entry.
    static let claudeService = "com.astrolens.claude"
    /// Default account name within the service.
    static let claudeAccount = "api-key"

    /// Reads the stored string for `service`/`account`, or nil if absent.
    static func read(service: String = claudeService,
                     account: String = claudeAccount) -> String? {
        var query: [String: Any] = baseQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty
        else { return nil }
        return value
    }

    /// Stores (or replaces) `value`. Returns true on success.
    @discardableResult
    static func store(_ value: String,
                      service: String = claudeService,
                      account: String = claudeAccount) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        // Remove any existing item first so we always upsert cleanly.
        SecItemDelete(baseQuery(service: service, account: account) as CFDictionary)

        var attributes = baseQuery(service: service, account: account)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(attributes as CFDictionary, nil)
        return status == errSecSuccess
    }

    /// Deletes the stored item. Returns true if it was removed (or didn't exist).
    @discardableResult
    static func delete(service: String = claudeService,
                       account: String = claudeAccount) -> Bool {
        let status = SecItemDelete(baseQuery(service: service, account: account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private static func baseQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
