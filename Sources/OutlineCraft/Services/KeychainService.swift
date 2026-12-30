import Foundation
import Security

/// Stores raw Outline VPN access keys (ss://, ssconf://, credentials) exclusively
/// in the macOS Keychain — never in UserDefaults or plaintext JSON files.
///
/// Includes an in-memory session cache so once a key is read during a session,
/// subsequent Connect/Disconnect actions never re-query the Keychain.
/// Paired with the stable local signing certificate (`scripts/setup-local-cert.sh`),
/// macOS recognizes the app identity across rebuilds and stops prompting for passwords.
final class KeychainService: @unchecked Sendable {
    static let shared = KeychainService()
    private let service = "org.outline.craft.access-keys"
    private let lock = NSLock()
    private var sessionCache: [UUID: String] = [:]

    private init() {}

    func saveKey(_ accessKey: String, for serverID: UUID) throws {
        let account = serverID.uuidString
        guard let data = accessKey.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        // Prefer SecItemUpdate to preserve existing Keychain ACLs ("Always Allow").
        let matchQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let updateAttrs: [String: Any] = [
            kSecValueData as String: data
        ]
        let updateStatus = SecItemUpdate(matchQuery as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecItemNotFound {
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                kSecValueData as String: data
            ]
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.osStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.osStatus(updateStatus)
        }

        lock.lock()
        sessionCache[serverID] = accessKey
        lock.unlock()
    }

    func loadKey(for serverID: UUID) throws -> String? {
        lock.lock()
        if let cached = sessionCache[serverID] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.osStatus(status)
        }

        lock.lock()
        sessionCache[serverID] = value
        lock.unlock()
        return value
    }

    func deleteKey(for serverID: UUID) {
        lock.lock()
        sessionCache.removeValue(forKey: serverID)
        lock.unlock()

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }

    enum KeychainError: LocalizedError {
        case encodingFailed
        case osStatus(OSStatus)

        var errorDescription: String? {
            switch self {
            case .encodingFailed:
                return "Could not encode access key for secure storage."
            case .osStatus(let code):
                if let message = SecCopyErrorMessageString(code, nil) as String? {
                    return "Keychain error (\(code)): \(message)"
                }
                return "Keychain error (\(code))."
            }
        }
    }
}
