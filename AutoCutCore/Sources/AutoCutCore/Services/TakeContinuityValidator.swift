import Foundation

/// 恢复被 LLM 误当作重拍丢弃的连续脚本句。
public struct TakeContinuityValidator: Sendable {
    public struct RecoveryRecord: Codable, Sendable {
        public let asrId: Int
        public let spokenText: String
        public let afterAsrId: Int
        public let reason: String

        public init(asrId: Int, spokenText: String, afterAsrId: Int, reason: String) {
            self.asrId = asrId
            self.spokenText = spokenText
            self.afterAsrId = afterAsrId
            self.reason = reason
        }
    }

    public struct Result: Sendable {
        public let response: LLMCutPlanResponse
        public let recoveries: [RecoveryRecord]

        public init(response: LLMCutPlanResponse, recoveries: [RecoveryRecord]) {
            self.response = response
            self.recoveries = recoveries
        }
    }

    public static let adjacencyToleranceMs: Double = 300
    public static let duplicateSimilarityThreshold: Double = 0.85

    public init() {}

    public func validate(
        _ response: LLMCutPlanResponse,
        transcripts: [VideoTranscript]
    ) -> Result {
        let pool = transcripts.flatMap(\.segments).sorted { $0.startMs < $1.startMs }
        let asrById = Dictionary(uniqueKeysWithValues: pool.map { ($0.id, $0) })
        var segments = response.segments.sorted { $0.sourceStartMs < $1.sourceStartMs }
        var discarded = response.discarded ?? []
        var recoveries: [RecoveryRecord] = []

        var changed = true
        while changed {
            changed = false
            segments.sort { $0.sourceStartMs < $1.sourceStartMs }

            for index in segments.indices {
                guard let anchorAsrId = segments[index].asrIds?.first,
                      var anchor = asrById[anchorAsrId] else { continue }

                var insertIndex = index + 1
                while let candidateIndex = discarded.firstIndex(where: { item in
                    isAdjacent(from: anchor, to: item)
                        && !isDuplicateTake(anchor.text, discardedText(for: item, pool: pool))
                }) {
                    let candidateDiscarded = discarded.remove(at: candidateIndex)
                    guard let recovered = makeRecoveredSegment(
                        from: candidateDiscarded,
                        pool: pool,
                        after: segments[index]
                    ), let recoveredAsrId = recovered.asrIds?.first,
                        let recoveredAsr = asrById[recoveredAsrId] else { continue }

                    segments.insert(recovered, at: insertIndex)
                    insertIndex += 1
                    recoveries.append(
                        RecoveryRecord(
                            asrId: recoveredAsrId,
                            spokenText: recovered.spokenText ?? "",
                            afterAsrId: anchor.id,
                            reason: "continuity recovered"
                        )
                    )
                    anchor = recoveredAsr
                    changed = true
                }

                if changed {
                    break
                }
            }
        }

        segments = segments
            .enumerated()
            .map { index, segment in
                LLMCutPlanResponse.Segment(
                    order: index,
                    scriptIndex: segment.scriptIndex ?? index,
                    theme: segment.theme,
                    spokenText: segment.spokenText,
                    videoFile: segment.videoFile,
                    sourceStartMs: segment.sourceStartMs,
                    sourceEndMs: segment.sourceEndMs,
                    confidence: segment.confidence,
                    reason: segment.reason,
                    asrIds: segment.asrIds
                )
            }

        return Result(response: LLMCutPlanResponse(segments: segments, discarded: discarded), recoveries: recoveries)
    }

    private func isAdjacent(from anchor: TranscriptSegment, to discarded: LLMCutPlanResponse.Discarded) -> Bool {
        abs(discarded.sourceStartMs - anchor.endMs) <= Self.adjacencyToleranceMs
    }

    private func isDuplicateTake(_ lhs: String, _ rhs: String) -> Bool {
        WordSpeechAnalyzer.textSimilarity(lhs, rhs) >= Self.duplicateSimilarityThreshold
    }

    private func discardedText(for discarded: LLMCutPlanResponse.Discarded, pool: [TranscriptSegment]) -> String {
        matchingAsrSegment(for: discarded, pool: pool)?.text ?? ""
    }

    private func matchingAsrSegment(
        for discarded: LLMCutPlanResponse.Discarded,
        pool: [TranscriptSegment]
    ) -> TranscriptSegment? {
        pool.first { segment in
            abs(segment.startMs - discarded.sourceStartMs) <= 5
                && abs(segment.endMs - discarded.sourceEndMs) <= 5
        }
    }

    private func makeRecoveredSegment(
        from discarded: LLMCutPlanResponse.Discarded,
        pool: [TranscriptSegment],
        after anchor: LLMCutPlanResponse.Segment
    ) -> LLMCutPlanResponse.Segment? {
        guard let asr = matchingAsrSegment(for: discarded, pool: pool) else { return nil }
        let spoken = AsrTextCleaner.displayText(asr.text)
        return LLMCutPlanResponse.Segment(
            order: (anchor.order ?? anchor.scriptIndex ?? 0) + 1,
            scriptIndex: anchor.scriptIndex,
            theme: anchor.theme,
            spokenText: spoken,
            videoFile: asr.videoFile,
            sourceStartMs: asr.startMs,
            sourceEndMs: asr.endMs,
            confidence: anchor.confidence,
            reason: "continuity recovered · \(discarded.reason ?? "adjacent script sentence")",
            asrIds: [asr.id]
        )
    }
}
