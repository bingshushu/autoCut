import Foundation

/// 将 LLM 选片结果对齐到 ASR 真值，并强制每条 segment 仅含一个 asrId。
public struct SegmentRefiner: Sendable {
    public init() {}

    public func refine(
        _ response: LLMCutPlanResponse,
        transcripts: [VideoTranscript]
    ) -> LLMCutPlanResponse {
        let segmentsByFile = Dictionary(grouping: transcripts.flatMap(\.segments)) { $0.videoFile }

        let expanded = response.segments
            .sorted { $0.sortOrder < $1.sortOrder }
            .flatMap { expandToSingleAsrSegments($0, segmentsByFile: segmentsByFile) }
            .sorted { $0.sourceStartMs < $1.sourceStartMs }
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

        return LLMCutPlanResponse(segments: expanded, discarded: response.discarded)
    }

    private func expandToSingleAsrSegments(
        _ segment: LLMCutPlanResponse.Segment,
        segmentsByFile: [String: [TranscriptSegment]]
    ) -> [LLMCutPlanResponse.Segment] {
        guard let ids = segment.asrIds, !ids.isEmpty else {
            return [segment]
        }

        let pool = segmentsByFile[segment.videoFile] ?? []
        let asrById = Dictionary(uniqueKeysWithValues: pool.map { ($0.id, $0) })

        return ids.compactMap { id in
            guard let asr = asrById[id] else { return nil }
            let spoken = AsrTextCleaner.displayText(asr.text)
            return LLMCutPlanResponse.Segment(
                order: segment.order,
                scriptIndex: segment.scriptIndex,
                theme: segment.theme,
                spokenText: spoken.isEmpty ? segment.spokenText : spoken,
                videoFile: segment.videoFile,
                sourceStartMs: asr.startMs,
                sourceEndMs: asr.endMs,
                confidence: segment.confidence,
                reason: segment.reason,
                asrIds: [id]
            )
        }
    }
}
