import Foundation
import Security

enum KeychainError: Error, Equatable {
    case unexpectedStatus(OSStatus)
}

enum KeychainStore {
    private static let service = Bundle.main.bundleIdentifier ?? "local.sshterm.SSHTerminal"

    static func save(_ data: Data, account: String) throws {
        var query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func load(account: String) throws -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        return result as? Data
    }

    static func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func savePassword(_ password: String, for hostID: UUID) throws {
        try save(Data(password.utf8), account: hostID.uuidString)
    }

    static func loadPassword(for hostID: UUID) throws -> String? {
        try load(account: hostID.uuidString).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// 管理鍵の秘密鍵を保存するKeychainアカウント。
    /// ホスト直保存 (account = host UUID) と名前空間を分離する。
    static func keyAccount(for keyID: UUID) -> String {
        "key.\(keyID.uuidString)"
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
