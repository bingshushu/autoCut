import AutoCutCore
import XCTest

final class AppSettingsTests: XCTestCase {
    func testDeepSeekChatCompletionsURLFromBaseURL() {
        var settings = AppSettings(deepSeekBaseURL: "https://api.deepseek.com")
        XCTAssertEqual(
            settings.deepSeekChatCompletionsURL()?.absoluteString,
            "https://api.deepseek.com/chat/completions"
        )
    }

    func testDeepSeekChatCompletionsURLNormalizesLegacyV1Path() {
        var settings = AppSettings(deepSeekBaseURL: "https://api.deepseek.com/v1/chat/completions")
        XCTAssertEqual(
            settings.deepSeekChatCompletionsURL()?.absoluteString,
            "https://api.deepseek.com/chat/completions"
        )
    }

    func testMigrateDeepSeekSettingsIfNeeded() {
        var settings = AppSettings(
            deepSeekBaseURL: "https://api.deepseek.com/v1/chat/completions",
            deepSeekModel: "deepseek-chat"
        )
        settings.migrateDeepSeekSettingsIfNeeded()
        XCTAssertEqual(settings.deepSeekBaseURL, AppSettings.defaultDeepSeekBaseURL)
    }

    func testDeepSeekChatCompletionOptionsDisableThinkingForFlash() {
        let settings = AppSettings(deepSeekModel: "deepseek-v4-flash")
        let options = settings.deepSeekChatCompletionOptions(for: settings.deepSeekModel)
        XCTAssertEqual(options.thinkingType, "disabled")
        XCTAssertNil(options.reasoningEffort)
    }

    func testDeepSeekChatCompletionOptionsForReasoner() {
        let settings = AppSettings(deepSeekModel: "deepseek-reasoner")
        let options = settings.deepSeekChatCompletionOptions(for: settings.deepSeekModel)
        XCTAssertEqual(options.thinkingType, "enabled")
        XCTAssertEqual(options.reasoningEffort, "high")
    }
}
