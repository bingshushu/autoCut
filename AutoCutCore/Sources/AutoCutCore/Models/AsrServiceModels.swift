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

    public init(segments: [AsrRemoteSegment], fullText: String? = nil, engine: String? = nil) {
        self.segments = segments
        self.fullText = fullText
        self.engine = engine
    }
}
