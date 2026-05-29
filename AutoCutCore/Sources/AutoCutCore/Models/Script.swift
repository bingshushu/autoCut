import Foundation

public enum CaptureMode: String, Codable, Sendable {
    case singleLongTake = "single_long_take"
    case multipleClips = "multiple_clips"

    /// 1 个视频视为长拍（含重拍）；多个视频视为独立片段，按列表顺序编排。
    public static func inferred(videoCount: Int) -> CaptureMode {
        videoCount <= 1 ? .singleLongTake : .multipleClips
    }
}

public struct ScriptSentence: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let text: String
    public let originalIndex: Int

    public init(id: Int, text: String, originalIndex: Int) {
        self.id = id
        self.text = text
        self.originalIndex = originalIndex
    }
}

public struct ParsedScript: Codable, Sendable {
    public let sentences: [ScriptSentence]
    public let rawText: String

    public init(sentences: [ScriptSentence], rawText: String) {
        self.sentences = sentences
        self.rawText = rawText
    }
}

public struct VideoInput: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var url: URL
    public var sortOrder: Int
    public var fileName: String

    public init(id: UUID = UUID(), url: URL, sortOrder: Int) {
        self.id = id
        self.url = url
        self.sortOrder = sortOrder
        self.fileName = url.lastPathComponent
    }
}
