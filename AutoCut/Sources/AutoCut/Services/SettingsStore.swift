import Foundation
import AutoCutCore

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            save()
        }
    }

    @Published var apiKey: String = "" {
        didSet {
            let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != apiKey {
                apiKey = trimmed
                return
            }
            SecretsStore.saveAPIKey(trimmed)
        }
    }

    @Published var xfyunSecretKey: String = "" {
        didSet {
            let trimmed = xfyunSecretKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != xfyunSecretKey {
                xfyunSecretKey = trimmed
                return
            }
            SecretsStore.saveXfyunSecretKey(trimmed)
        }
    }

    @Published var xfyunAccessKeySecret: String = "" {
        didSet {
            let trimmed = xfyunAccessKeySecret.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != xfyunAccessKeySecret {
                xfyunAccessKeySecret = trimmed
                return
            }
            SecretsStore.saveXfyunAccessKeySecret(trimmed)
        }
    }

    private let defaults = UserDefaults.standard
    private let settingsKey = "autocut.settings"

    init() {
        if let data = defaults.data(forKey: settingsKey),
           let migrated = Self.migrateSettingsData(data),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: migrated) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        settings.migrateDeepSeekSettingsIfNeeded()
        apiKey = SecretsStore.loadAPIKey().trimmingCharacters(in: .whitespacesAndNewlines)
        xfyunSecretKey = SecretsStore.loadXfyunSecretKey().trimmingCharacters(in: .whitespacesAndNewlines)
        xfyunAccessKeySecret = SecretsStore.loadXfyunAccessKeySecret()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func save() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: settingsKey)
        }
    }

    var bundledTemplateURL: URL? {
        if let url = Bundle.main.url(forResource: "draft_template", withExtension: "json") {
            return url
        }
        let devPath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/draft_template.json")
        if FileManager.default.fileExists(atPath: devPath.path) {
            return devPath
        }
        return nil
    }

    private static func migrateSettingsData(_ data: Data) -> Data? {
        guard var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return data
        }

        if json["asrEngine"] as? String == "paraformer" {
            json["asrEngine"] = AsrEngine.ifasrLLM.rawValue
        }
        json.removeValue(forKey: "paraformerServiceURL")
        json.removeValue(forKey: "forcedAlignMode")
        json.removeValue(forKey: "forcedAlignServiceURL")

        return try? JSONSerialization.data(withJSONObject: json)
    }
}
