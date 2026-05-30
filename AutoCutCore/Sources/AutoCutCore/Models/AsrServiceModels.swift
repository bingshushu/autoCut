import Foundation

public struct AsrServiceHealth: Codable, Sendable {
    public let status: String
    public let model: String
    public let ready: Bool
    public let engine: String?

    public init(status: String, model: String, ready: Bool, engine: String? = nil) {
        self.status = status
        self.model = model
        self.ready = ready
        self.engine = engine
    }
}

public struct AsrTranscribeRequest: Codable, Sendable {
    public let audioPath: String
    public let videoFile: String
    public let language: String?

    public init(audioPath: String, videoFile: String, language: String? = "zh") {
        self.audioPath = audioPath
        self.videoFile = videoFile
        self.language = language
    }
}

public struct AsrRemoteSegment: Codable, Sendable {
    public let text: String
    public let startMs: Double
    public let endMs: Double
    public let words: [TranscriptWord]?

    public init(text: String, startMs: Double, endMs: Double, words: [TranscriptWord]? = nil) {
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.words = words
    }
}

public struct AsrTranscribeResponse: Codable, Sendable {
    public let segments: [AsrRemoteSegment]
    public let fullText: String?
    public let engine: String?
    public let paraformerRaw: ParaformerRawVideoDump?

    public init(
        segments: [AsrRemoteSegment],
        fullText: String? = nil,
        engine: String? = nil,
        paraformerRaw: ParaformerRawVideoDump? = nil
    ) {
        self.segments = segments
        self.fullText = fullText
        self.engine = engine
        self.paraformerRaw = paraformerRaw
    }
}

/// FunASR sentence_info 单句原样 dump。
public struct ParaformerRawSentenceDump: Codable, Sendable, Equatable {
    public let text: String
    public let start: Double
    public let end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// 单个视频对应一次 Paraformer 转写的完整原样 dump。
public struct ParaformerRawVideoDump: Codable, Sendable, Equatable {
    public let videoFile: String
    public let audioPath: String
    public let modelName: String
    public let text: String
    public let sentenceInfo: [ParaformerRawSentenceDump]

    public init(
        videoFile: String,
        audioPath: String,
        modelName: String,
        text: String,
        sentenceInfo: [ParaformerRawSentenceDump]
    ) {
        self.videoFile = videoFile
        self.audioPath = audioPath
        self.modelName = modelName
        self.text = text
        self.sentenceInfo = sentenceInfo
    }
}
