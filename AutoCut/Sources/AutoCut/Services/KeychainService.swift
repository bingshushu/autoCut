import AutoCutCore
import Foundation
import Security

enum KeychainService {
    private static let service = "com.autocut.app"

    private enum Account {
        static let deepSeekAPIKey = "deepseek_api_key"
        static let xfyunSecretKey = "xfyun_secret_key"
        static let xfyunAccessKeySecret = "xfyun_access_key_secret"
    }

    static func saveAPIKey(_ key: String) throws {
        try save(key, account: Account.deepSeekAPIKey)
    }

    static func loadAPIKey() -> String {
        load(account: Account.deepSeekAPIKey)
    }

    static func deleteAPIKey() {
        delete(account: Account.deepSeekAPIKey)
    }

    static func saveXfyunSecretKey(_ key: String) throws {
        try save(key, account: Account.xfyunSecretKey)
    }

    static func loadXfyunSecretKey() -> String {
        load(account: Account.xfyunSecretKey)
    }

    static func saveXfyunAccessKeySecret(_ key: String) throws {
        try save(key, account: Account.xfyunAccessKeySecret)
    }

    static func loadXfyunAccessKeySecret() -> String {
        load(account: Account.xfyunAccessKeySecret)
    }

    private static func save(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AutoCutError.draftWriteFailed("无法保存密钥到 Keychain")
        }
    }

    private static func load(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
