import Foundation

public struct TranscribeVideoResult: Sendable {
    public let raw: VideoTranscript
    public let final: VideoTranscript
    public let asrEngineUsed: String

    public init(raw: VideoTranscript, final: VideoTranscript, asrEngineUsed: String) {
        self.raw = raw
        self.final = final
        self.asrEngineUsed = asrEngineUsed
    }
}

public struct TranscribeAllResult: Sendable {
    public let transcripts: [VideoTranscript]
    public let rawTranscripts: [VideoTranscript]
    public let asrEnginesUsed: [String]

    public init(
        transcripts: [VideoTranscript],
        rawTranscripts: [VideoTranscript],
        asrEnginesUsed: [String] = []
    ) {
        self.transcripts = transcripts
        self.rawTranscripts = rawTranscripts
        self.asrEnginesUsed = asrEnginesUsed
    }
}
