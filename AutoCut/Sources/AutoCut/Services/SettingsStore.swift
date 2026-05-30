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
            if !trimmed.isEmpty {
                try? KeychainService.saveAPIKey(trimmed)
            }
        }
    }

    @Published var xfyunSecretKey: String = "" {
        didSet {
            let trimmed = xfyunSecretKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != xfyunSecretKey {
                xfyunSecretKey = trimmed
                return
            }
            if !trimmed.isEmpty {
                try? KeychainService.saveXfyunSecretKey(trimmed)
            }
        }
    }

    @Published var xfyunAccessKeySecret: String = "" {
        didSet {
            let trimmed = xfyunAccessKeySecret.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != xfyunAccessKeySecret {
                xfyunAccessKeySecret = trimmed
                return
            }
            if !trimmed.isEmpty {
                try? KeychainService.saveXfyunAccessKeySecret(trimmed)
            }
        }
    }

    private let defaults = UserDefaults.standard
    private let settingsKey = "autocut.settings"

    init() {
        if let data = defaults.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        settings.migrateDeepSeekSettingsIfNeeded()
        settings.migrateServiceSettingsIfNeeded()
        apiKey = KeychainService.loadAPIKey().trimmingCharacters(in: .whitespacesAndNewlines)
        xfyunSecretKey = KeychainService.loadXfyunSecretKey().trimmingCharacters(in: .whitespacesAndNewlines)
        xfyunAccessKeySecret = KeychainService.loadXfyunAccessKeySecret()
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
}
