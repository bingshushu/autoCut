import Foundation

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

    public init(
        id: Int,
        text: String,
        startMs: Double,
        endMs: Double,
        videoFile: String,
        words: [TranscriptWord] = []
    ) {
        self.id = id
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.videoFile = videoFile
        self.words = words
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
