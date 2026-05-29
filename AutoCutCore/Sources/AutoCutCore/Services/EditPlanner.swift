import Foundation

public struct EditPlanner: Sendable {
    public init() {}

    /// 按 LLM 选片结果（03）直接生成 CutPlan，不再做连续性恢复 / 词级裁剪 / 最短时长过滤。
    public func buildCutPlan(
        llmResponse: LLMCutPlanResponse,
        transcripts: [VideoTranscript],
        gapMs: Double
    ) -> CutPlan {
        let pathByFile = Dictionary(uniqueKeysWithValues: transcripts.map { ($0.videoFile, $0.videoPath) })
        let asrById = Dictionary(uniqueKeysWithValues: transcripts.flatMap(\.segments).map { ($0.id, $0) })

        let sorted = llmResponse.segments.sorted { $0.sortOrder < $1.sortOrder }

        var timelineMs: Double = 0
        var segments: [CutSegment] = []

        for (index, item) in sorted.enumerated() {
            let bounds = sourceBounds(for: item, asrById: asrById)
            guard bounds.endMs > bounds.startMs else { continue }

            let videoPath = pathByFile[item.videoFile] ?? transcripts.first?.videoPath ?? ""
            let scriptText = scriptText(for: item, asrById: asrById)

            var reasonParts: [String] = []
            if let theme = item.theme, !theme.isEmpty { reasonParts.append(theme) }
            if let reason = item.reason, !reason.isEmpty { reasonParts.append(reason) }
            let reason = reasonParts.joined(separator: " · ")

            let duration = bounds.endMs - bounds.startMs
            let targetStart = timelineMs
            let targetEnd = timelineMs + duration
            timelineMs = targetEnd + gapMs

            segments.append(
                CutSegment(
                    scriptIndex: item.scriptIndex ?? index,
                    scriptText: scriptText,
                    videoFile: item.videoFile,
                    videoPath: videoPath,
                    sourceStartMs: bounds.startMs,
                    sourceEndMs: bounds.endMs,
                    targetStartMs: targetStart,
                    targetEndMs: targetEnd,
                    confidence: item.confidence ?? 0.8,
                    reason: reason,
                    asrIds: item.asrIds
                )
            )
        }

        let discarded = (llmResponse.discarded ?? []).map { item in
            DiscardedRange(
                videoFile: item.videoFile ?? transcripts.first?.videoFile ?? "",
                sourceStartMs: item.sourceStartMs,
                sourceEndMs: item.sourceEndMs,
                reason: item.reason ?? ""
            )
        }

        return CutPlan(segments: segments, discarded: discarded, gapMs: gapMs)
    }

    /// ASR 顺序回退：按时间轴保留有效口播段。
    public func fallbackPlanFromASR(
        transcripts: [VideoTranscript],
        gapMs: Double
    ) -> CutPlan {
        let pathByFile = Dictionary(uniqueKeysWithValues: transcripts.map { ($0.videoFile, $0.videoPath) })
        var timelineMs: Double = 0
        var segments: [CutSegment] = []

        let allSegments = transcripts.flatMap(\.segments).sorted { $0.startMs < $1.startMs }

        for asrSeg in allSegments {
            let duration = asrSeg.endMs - asrSeg.startMs
            guard duration >= 1200 else { continue }

            let targetStart = timelineMs
            let targetEnd = timelineMs + duration
            timelineMs = targetEnd + gapMs

            segments.append(
                CutSegment(
                    scriptIndex: segments.count,
                    scriptText: AsrTextCleaner.displayText(asrSeg.text),
                    videoFile: asrSeg.videoFile,
                    videoPath: pathByFile[asrSeg.videoFile] ?? "",
                    sourceStartMs: asrSeg.startMs,
                    sourceEndMs: asrSeg.endMs,
                    targetStartMs: targetStart,
                    targetEndMs: targetEnd,
                    confidence: 0.45,
                    reason: "ASR 顺序回退",
                    asrIds: [asrSeg.id]
                )
            )
        }

        return CutPlan(segments: segments, gapMs: gapMs)
    }

    public func applyTimeline(from plan: CutPlan, gapMs: Double) -> CutPlan {
        var updated = plan
        var timelineMs: Double = 0
        for index in updated.segments.indices {
            let duration = updated.segments[index].sourceDurationMs
            updated.segments[index].targetStartMs = timelineMs
            updated.segments[index].targetEndMs = timelineMs + duration
            timelineMs = updated.segments[index].targetEndMs + gapMs
        }
        updated.gapMs = gapMs
        return updated
    }

    private func sourceBounds(
        for item: LLMCutPlanResponse.Segment,
        asrById: [Int: TranscriptSegment]
    ) -> (startMs: Double, endMs: Double) {
        var startMs = item.sourceStartMs
        var endMs = item.sourceEndMs
        if endMs > startMs {
            return (startMs, endMs)
        }

        let matched = (item.asrIds ?? []).compactMap { asrById[$0] }
        guard !matched.isEmpty else {
            return (startMs, endMs)
        }

        startMs = matched.map(\.startMs).min() ?? startMs
        endMs = matched.map(\.endMs).max() ?? endMs
        return (startMs, endMs)
    }

    private func scriptText(
        for item: LLMCutPlanResponse.Segment,
        asrById: [Int: TranscriptSegment]
    ) -> String {
        let spoken = item.spokenText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !spoken.isEmpty {
            return spoken
        }
        let texts = (item.asrIds ?? []).compactMap { asrById[$0] }.map { AsrTextCleaner.displayText($0.text) }
        return texts.joined()
    }
}
