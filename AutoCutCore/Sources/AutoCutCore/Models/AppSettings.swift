import Foundation

public struct AppSettings: Codable, Sendable {
    public var jianyingDraftPath: String
    public var deepSeekBaseURL: String
    public var deepSeekModel: String
    /// FunASR Paraformer sidecar 地址（默认本机 9849）
    public var paraformerServiceURL: String = AppSettings.defaultParaformerServiceURL
    /// ASR 引擎：本地 Paraformer 或讯飞云端
    public var asrEngine: AsrEngine = .paraformer
    /// 讯飞开放平台 AppId
    public var xfyunAppId: String = ""
    /// 讯飞大模型版 Access Key Id
    public var xfyunAccessKeyId: String = ""
    /// 讯飞大模型版 language 参数（autodialect / autominor）
    public var xfyunLlmLanguage: String = "autodialect"
    /// 时间戳 forced alignment：off / auto / remote
    public var forcedAlignMode: ForcedAlignMode = .auto
    /// 对齐 sidecar 地址（默认本机 9848）
    public var forcedAlignServiceURL: String = AppSettings.defaultForcedAlignServiceURL
    public var gapBetweenSentencesMs: Double

    public static let defaultJianyingPath = NSHomeDirectory()
        + "/Movies/JianyingPro/User Data/Projects/com.lveditor.draft"

    /// OpenAI 兼容 base_url，见 https://api-docs.deepseek.com/zh-cn/
    public static let defaultDeepSeekBaseURL = "https://api.deepseek.com"

    /// 推荐默认：deepseek-v4-flash（非思考模式，适合 JSON 编排输出）
    public static let defaultDeepSeekModel = "deepseek-v4-flash"

    public static let defaultParaformerServiceURL = "http://127.0.0.1:9849"
    public static let defaultParaformerServicePort = 9849
    public static let defaultForcedAlignServiceURL = "http://127.0.0.1:9848"
    public static let defaultForcedAlignServicePort = 9848

    public static let xfyunLlmLanguages: [String] = [
        "autodialect",
        "autominor",
    ]

    public static let deepSeekModels: [String] = [
        "deepseek-v4-flash",
        "deepseek-v4-pro",
        "deepseek-chat",
        "deepseek-reasoner",
    ]

    /// DeepSeek 请求参数，见 https://api-docs.deepseek.com/zh-cn/api/create-chat-completion
    public struct ChatCompletionOptions: Sendable {
        public let thinkingType: String
        public let reasoningEffort: String?

        public init(thinkingType: String, reasoningEffort: String? = nil) {
            self.thinkingType = thinkingType
            self.reasoningEffort = reasoningEffort
        }
    }

    /// 剪辑编排使用 JSON Output，需关闭思考模式以节省输出 token 并启用 temperature。
    /// deepseek-reasoner / deepseek-chat 为兼容别名，分别对应 v4-flash 思考/非思考模式。
    public func deepSeekChatCompletionOptions(for model: String) -> ChatCompletionOptions {
        switch model {
        case "deepseek-reasoner":
            return ChatCompletionOptions(thinkingType: "enabled", reasoningEffort: "high")
        default:
            return ChatCompletionOptions(thinkingType: "disabled")
        }
    }

    public init(
        jianyingDraftPath: String = AppSettings.defaultJianyingPath,
        deepSeekBaseURL: String = AppSettings.defaultDeepSeekBaseURL,
        deepSeekModel: String = AppSettings.defaultDeepSeekModel,
        paraformerServiceURL: String = AppSettings.defaultParaformerServiceURL,
        asrEngine: AsrEngine = .paraformer,
        xfyunAppId: String = "",
        xfyunAccessKeyId: String = "",
        xfyunLlmLanguage: String = "autodialect",
        forcedAlignMode: ForcedAlignMode = .auto,
        forcedAlignServiceURL: String = AppSettings.defaultForcedAlignServiceURL,
        gapBetweenSentencesMs: Double = 0
    ) {
        self.jianyingDraftPath = jianyingDraftPath
        self.deepSeekBaseURL = deepSeekBaseURL
        self.deepSeekModel = deepSeekModel
        self.paraformerServiceURL = paraformerServiceURL
        self.asrEngine = asrEngine
        self.xfyunAppId = xfyunAppId
        self.xfyunAccessKeyId = xfyunAccessKeyId
        self.xfyunLlmLanguage = xfyunLlmLanguage
        self.forcedAlignMode = forcedAlignMode
        self.forcedAlignServiceURL = forcedAlignServiceURL
        self.gapBetweenSentencesMs = gapBetweenSentencesMs
    }

    /// 将 base_url 解析为 `/chat/completions` 完整地址（兼容旧版存完整 URL 的配置）
    public func deepSeekChatCompletionsURL() -> URL? {
        var trimmed = deepSeekBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }

        if trimmed.hasSuffix("/v1/chat/completions") {
            let normalized = trimmed.replacingOccurrences(of: "/v1/chat/completions", with: "/chat/completions")
            return URL(string: normalized)
        }

        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }

        return URL(string: trimmed + "/chat/completions")
    }

    public func normalizedParaformerServiceURL() -> URL? {
        let trimmed = paraformerServiceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return URL(string: Self.defaultParaformerServiceURL)
        }
        return URL(string: trimmed)
    }

    public func normalizedForcedAlignServiceURL() -> URL? {
        let trimmed = forcedAlignServiceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return URL(string: Self.defaultForcedAlignServiceURL)
        }
        return URL(string: trimmed)
    }

    public func xfyunCredentials(secretKey: String, accessKeySecret: String) -> XfyunCredentials {
        XfyunCredentials(
            appId: xfyunAppId,
            secretKey: secretKey,
            accessKeyId: xfyunAccessKeyId,
            accessKeySecret: accessKeySecret,
            llmLanguage: xfyunLlmLanguage
        )
    }

    public mutating func migrateServiceSettingsIfNeeded() {
        if paraformerServiceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            paraformerServiceURL = Self.defaultParaformerServiceURL
        }
        if forcedAlignServiceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            forcedAlignServiceURL = Self.defaultForcedAlignServiceURL
        }
    }

    public mutating func migrateDeepSeekSettingsIfNeeded() {
        let legacyBaseURLs = [
            "https://api.deepseek.com/v1/chat/completions",
            "https://api.deepseek.com/v1",
        ]
        if legacyBaseURLs.contains(deepSeekBaseURL)
            || deepSeekBaseURL.hasSuffix("/chat/completions")
            || deepSeekBaseURL.hasSuffix("/v1/chat/completions") {
            deepSeekBaseURL = Self.defaultDeepSeekBaseURL
        }
    }
}

public struct VideoAssetMetadata: Sendable {
    public let path: String
    public let fileName: String
    public let durationUs: Int64
    public let width: Int
    public let height: Int
    public let hasAudio: Bool

    public init(path: String, fileName: String, durationUs: Int64, width: Int, height: Int, hasAudio: Bool) {
        self.path = path
        self.fileName = fileName
        self.durationUs = durationUs
        self.width = width
        self.height = height
        self.hasAudio = hasAudio
    }
}

public enum AutoCutError: LocalizedError, Sendable {
    case noVideos
    case transcriptionFailed(String)
    case alignmentFailed(String)
    case draftWriteFailed(String)
    case draftReadFailed(String)
    case missingAPIKey
    case missingTemplate
    case fileNotFound(String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .noVideos: return "请至少添加一个视频文件"
        case .transcriptionFailed(let msg): return "转写失败：\(msg)"
        case .alignmentFailed(let msg): return "对齐失败：\(msg)"
        case .draftWriteFailed(let msg): return "草稿写入失败：\(msg)"
        case .draftReadFailed(let msg): return "草稿读取失败：\(msg)"
        case .missingAPIKey: return "请先在设置中配置 DeepSeek API Key"
        case .missingTemplate: return "找不到剪映草稿模板"
        case .fileNotFound(let path): return "文件不存在：\(path)"
        case .invalidResponse: return "服务返回了无效响应"
        }
    }
}

public enum ProcessingStage: String, Sendable {
    case idle
    case transcribing
    case aligning
    case planning
    case writingDraft
    case completed
    case failed
}
