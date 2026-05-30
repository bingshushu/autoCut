import Foundation

public struct CutSegment: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var scriptIndex: Int
    public var scriptText: String
    public var videoFile: String
    public var videoPath: String
    public var sourceStartMs: Double
    public var sourceEndMs: Double
    public var targetStartMs: Double
    public var targetEndMs: Double
    public var confidence: Double
    public var reason: String
    /// 引用的 ASR 段 id，供后续边界微调使用。
    public var asrIds: [Int]?
    /// 按标点拆分的短字幕；仅当 phrase 数 > 1 时有值。
    public var subtitlePhrases: [SubtitlePhrase]?

    public init(
        id: UUID = UUID(),
        scriptIndex: Int,
        scriptText: String,
        videoFile: String,
        videoPath: String,
        sourceStartMs: Double,
        sourceEndMs: Double,
        targetStartMs: Double = 0,
        targetEndMs: Double = 0,
        confidence: Double = 1.0,
        reason: String = "",
        asrIds: [Int]? = nil,
        subtitlePhrases: [SubtitlePhrase]? = nil
    ) {
        self.id = id
        self.scriptIndex = scriptIndex
        self.scriptText = scriptText
        self.videoFile = videoFile
        self.videoPath = videoPath
        self.sourceStartMs = sourceStartMs
        self.sourceEndMs = sourceEndMs
        self.targetStartMs = targetStartMs
        self.targetEndMs = targetEndMs
        self.confidence = confidence
        self.reason = reason
        self.asrIds = asrIds
        self.subtitlePhrases = subtitlePhrases
    }

    public var sourceDurationMs: Double { max(0, sourceEndMs - sourceStartMs) }
    public var targetDurationMs: Double { max(0, targetEndMs - targetStartMs) }
}

public struct DiscardedRange: Codable, Hashable, Sendable {
    public let videoFile: String
    public let sourceStartMs: Double
    public let sourceEndMs: Double
    public let reason: String

    public init(videoFile: String, sourceStartMs: Double, sourceEndMs: Double, reason: String) {
        self.videoFile = videoFile
        self.sourceStartMs = sourceStartMs
        self.sourceEndMs = sourceEndMs
        self.reason = reason
    }
}

public struct CutPlan: Codable, Sendable {
    public var segments: [CutSegment]
    public var discarded: [DiscardedRange]
    public var gapMs: Double

    public init(segments: [CutSegment], discarded: [DiscardedRange] = [], gapMs: Double = 0) {
        self.segments = segments
        self.discarded = discarded
        self.gapMs = gapMs
    }

    public var totalDurationMs: Double {
        segments.last.map { $0.targetEndMs } ?? 0
    }
}

public struct AlignmentCandidate: Codable, Sendable {
    public let scriptIndex: Int
    public let transcriptSegmentId: Int
    public let score: Double
}

public struct LLMCutPlanResponse: Codable, Sendable {
    public struct Segment: Codable, Sendable {
        public let order: Int?
        public let scriptIndex: Int?
        public let theme: String?
        public let spokenText: String?
        public let videoFile: String
        public let sourceStartMs: Double
        public let sourceEndMs: Double
        public let confidence: Double?
        public let reason: String?
        /// 引用的 ASR 段 id（每条 segment 应对应单句）。
        public let asrIds: [Int]?

        public init(
            order: Int? = nil,
            scriptIndex: Int? = nil,
            theme: String? = nil,
            spokenText: String? = nil,
            videoFile: String,
            sourceStartMs: Double,
            sourceEndMs: Double,
            confidence: Double? = nil,
            reason: String? = nil,
            asrIds: [Int]? = nil
        ) {
            self.order = order
            self.scriptIndex = scriptIndex
            self.theme = theme
            self.spokenText = spokenText
            self.videoFile = videoFile
            self.sourceStartMs = sourceStartMs
            self.sourceEndMs = sourceEndMs
            self.confidence = confidence
            self.reason = reason
            self.asrIds = asrIds
        }

        public var sortOrder: Int {
            order ?? scriptIndex ?? 0
        }
    }

    public struct Discarded: Codable, Sendable {
        public let videoFile: String?
        public let sourceStartMs: Double
        public let sourceEndMs: Double
        public let reason: String?

        public init(
            videoFile: String? = nil,
            sourceStartMs: Double,
            sourceEndMs: Double,
            reason: String? = nil
        ) {
            self.videoFile = videoFile
            self.sourceStartMs = sourceStartMs
            self.sourceEndMs = sourceEndMs
            self.reason = reason
        }
    }

    public let segments: [Segment]
    public let discarded: [Discarded]?

    public init(segments: [Segment], discarded: [Discarded]? = nil) {
        self.segments = segments
        self.discarded = discarded
    }
}
