import Foundation

public struct TranscriptClipRun: Codable, Hashable, Sendable {
    public let startMs: Double
    public let endMs: Double
    public let text: String
    public let words: [TranscriptWord]

    public init(startMs: Double, endMs: Double, text: String, words: [TranscriptWord]) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.words = words
    }
}

public struct TranscriptWord: Codable, Hashable, Sendable {
    public let text: String
    public let startMs: Double
    public let endMs: Double

    public init(text: String, startMs: Double, endMs: Double) {
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
    }
}

public struct TranscriptSegment: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let text: String
    public let startMs: Double
    public let endMs: Double
    public let videoFile: String
    public var words: [TranscriptWord]
    /// 句内修复后若中间有删词，拆成多段连续 clip；nil 表示整段 `[startMs, endMs]` 一条 clip。
    public var clipRuns: [TranscriptClipRun]?

    public init(
        id: Int,
        text: String,
        startMs: Double,
        endMs: Double,
        videoFile: String,
        words: [TranscriptWord] = [],
        clipRuns: [TranscriptClipRun]? = nil
    ) {
        self.id = id
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.videoFile = videoFile
        self.words = words
        self.clipRuns = clipRuns
    }
}

public struct VideoTranscript: Codable, Sendable {
    public let videoFile: String
    public let videoPath: String
    public let segments: [TranscriptSegment]

    public init(videoFile: String, videoPath: String, segments: [TranscriptSegment]) {
        self.videoFile = videoFile
        self.videoPath = videoPath
        self.segments = segments
    }
}
