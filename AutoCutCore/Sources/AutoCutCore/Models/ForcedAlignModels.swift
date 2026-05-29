import Foundation

public enum ForcedAlignMode: String, Codable, CaseIterable, Sendable {
    case off = "off"
    case auto = "auto"
    case remote = "remote"

    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .auto: return "自动（服务可用则对齐）"
        case .remote: return "强制远程对齐"
        }
    }
}

public struct ForcedAlignHealth: Codable, Sendable {
    public let status: String
    public let ready: Bool
    public let faZhReady: Bool
    public let backends: [String]
    public let faZhError: String?

    enum CodingKeys: String, CodingKey {
        case status
        case ready
        case faZhReady
        case backends
        case faZhError
    }

    public init(
        status: String,
        ready: Bool,
        faZhReady: Bool,
        backends: [String],
        faZhError: String? = nil
    ) {
        self.status = status
        self.ready = ready
        self.faZhReady = faZhReady
        self.backends = backends
        self.faZhError = faZhError
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(String.self, forKey: .status)
        ready = try container.decode(Bool.self, forKey: .ready)
        faZhReady = try container.decode(Bool.self, forKey: .faZhReady)
        backends = try container.decode([String].self, forKey: .backends)
        faZhError = try container.decodeIfPresent(String.self, forKey: .faZhError)
    }
}

public struct ForcedAlignSegmentRequest: Codable, Sendable {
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

public struct ForcedAlignRequest: Codable, Sendable {
    public let audioPath: String
    public let videoFile: String
    public let backend: String
    public let segments: [ForcedAlignSegmentRequest]

    public init(
        audioPath: String,
        videoFile: String,
        segments: [ForcedAlignSegmentRequest]
    ) {
        self.audioPath = audioPath
        self.videoFile = videoFile
        self.backend = "fa-zh"
        self.segments = segments
    }
}

public struct ForcedAlignRemoteSegment: Codable, Sendable {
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

public struct ForcedAlignResponse: Codable, Sendable {
    public let segments: [ForcedAlignRemoteSegment]
    public let backend: String
    public let fullText: String?

    public init(segments: [ForcedAlignRemoteSegment], backend: String = "fa-zh", fullText: String? = nil) {
        self.segments = segments
        self.backend = backend
        self.fullText = fullText
    }
}

public struct TranscribeVideoResult: Sendable {
    public let raw: VideoTranscript
    public let final: VideoTranscript
    public let alignmentApplied: Bool
    public let asrEngineUsed: String
    public let paraformerRaw: ParaformerRawVideoDump?

    public init(
        raw: VideoTranscript,
        final: VideoTranscript,
        alignmentApplied: Bool,
        asrEngineUsed: String,
        paraformerRaw: ParaformerRawVideoDump? = nil
    ) {
        self.raw = raw
        self.final = final
        self.alignmentApplied = alignmentApplied
        self.asrEngineUsed = asrEngineUsed
        self.paraformerRaw = paraformerRaw
    }
}

public struct TranscribeAllResult: Sendable {
    public let transcripts: [VideoTranscript]
    public let rawTranscripts: [VideoTranscript]
    public let asrEnginesUsed: [String]
    public let paraformerRawDumps: [ParaformerRawVideoDump]
    public let alignmentApplied: Bool

    public init(
        transcripts: [VideoTranscript],
        rawTranscripts: [VideoTranscript],
        asrEnginesUsed: [String] = [],
        paraformerRawDumps: [ParaformerRawVideoDump] = [],
        alignmentApplied: Bool
    ) {
        self.transcripts = transcripts
        self.rawTranscripts = rawTranscripts
        self.asrEnginesUsed = asrEnginesUsed
        self.paraformerRawDumps = paraformerRawDumps
        self.alignmentApplied = alignmentApplied
    }
}
