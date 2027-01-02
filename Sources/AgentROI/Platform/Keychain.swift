import Foundation
import Security

/// The only place a credential is ever stored. Items stay on this Mac and are readable only while it is unlocked.
enum Keychain {
    enum Failure: LocalizedError {
        case status(OSStatus)
        var errorDescription: String? {
            guard case .status(let code) = self else { return nil }
            return "Keychain error: \((SecCopyErrorMessageString(code, nil) as String?) ?? String(code))"
        }
    }
    static let copilotToken = "github-copilot-billing-token"
    private static let service = Isolation.folder == nil ? "com.agentroi.app" : "com.agentroi.app.test"

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }
    static func read(_ account: String) -> String? {
        var lookup = query(account), item: CFTypeRef?
        lookup[kSecReturnData] = true; lookup[kSecMatchLimit] = kSecMatchLimitOne
        guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ value: String, as account: String) throws {
        let attributes: [CFString: Any] = [kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query(account).merging(attributes) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure.status(status) }
    }
    static func delete(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
}
