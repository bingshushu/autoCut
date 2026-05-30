import Foundation

public enum AsrEngine: String, Codable, CaseIterable, Sendable {
    case paraformer
    case ifasrStandard = "ifasr_standard"
    case ifasrLLM = "ifasr_llm"

    public var displayName: String {
        switch self {
        case .paraformer:
            return "本地 Paraformer"
        case .ifasrStandard:
            return "讯飞录音转写标准版"
        case .ifasrLLM:
            return "讯飞录音转写大模型"
        }
    }

    public var engineIdentifier: String {
        rawValue
    }
}
