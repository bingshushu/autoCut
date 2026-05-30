import Foundation

/// 本地凭证存储（UserDefaults）。不访问 Keychain，避免 Xcode 调试重签反复弹密码。
enum SecretsStore {
    private static let defaults = UserDefaults.standard

    private enum Key {
        static let deepSeekAPIKey = "autocut.secrets.deepseek_api_key"
        static let xfyunSecretKey = "autocut.secrets.xfyun_secret_key"
        static let xfyunAccessKeySecret = "autocut.secrets.xfyun_access_key_secret"
    }

    static func loadAPIKey() -> String {
        defaults.string(forKey: Key.deepSeekAPIKey) ?? ""
    }

    static func saveAPIKey(_ key: String) {
        defaults.set(key, forKey: Key.deepSeekAPIKey)
    }

    static func loadXfyunSecretKey() -> String {
        defaults.string(forKey: Key.xfyunSecretKey) ?? ""
    }

    static func saveXfyunSecretKey(_ key: String) {
        defaults.set(key, forKey: Key.xfyunSecretKey)
    }

    static func loadXfyunAccessKeySecret() -> String {
        defaults.string(forKey: Key.xfyunAccessKeySecret) ?? ""
    }

    static func saveXfyunAccessKeySecret(_ key: String) {
        defaults.set(key, forKey: Key.xfyunAccessKeySecret)
    }
}
