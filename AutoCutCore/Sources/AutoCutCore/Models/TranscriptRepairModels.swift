import Foundation

public struct LLMTranscriptRepairResponse: Codable, Sendable {
    public struct Repair: Codable, Sendable {
        public let asrId: Int
        public let cleanedText: String
        /// 要保留的 word 下标（0-based，对应 payload 中 words 顺序）
        public let keepWordIndices: [Int]
        public let issues: [String]?
        /// true = 整句应丢弃（如半截口误）
        public let discard: Bool?

        public init(
            asrId: Int,
            cleanedText: String,
            keepWordIndices: [Int],
            issues: [String]? = nil,
            discard: Bool? = nil
        ) {
            self.asrId = asrId
            self.cleanedText = cleanedText
            self.keepWordIndices = keepWordIndices
            self.issues = issues
            self.discard = discard
        }
    }

    public let repairs: [Repair]

    public init(repairs: [Repair]) {
        self.repairs = repairs
    }
}

public struct TranscriptSpeechRepairResult: Sendable {
    public let transcripts: [VideoTranscript]
    public let discardedRepairIds: Set<Int>

    public init(transcripts: [VideoTranscript], discardedRepairIds: Set<Int>) {
        self.transcripts = transcripts
        self.discardedRepairIds = discardedRepairIds
    }
}
