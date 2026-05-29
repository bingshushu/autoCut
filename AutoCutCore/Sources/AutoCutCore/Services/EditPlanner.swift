import Foundation

public struct EditPlanner: Sendable {
    private struct ClipSlice {
        let asrIds: [Int]
        let sourceStartMs: Double
        let sourceEndMs: Double
        let scriptText: String
    }

    /// LLM 已选句子的最短 clip 时长；低于此值才视为无效片段。
    private static let minSelectedClipDurationMs: Double = 200

    public init() {}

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
            let slices = buildClipSlices(for: item, asrById: asrById)
            let videoPath = pathByFile[item.videoFile] ?? transcripts.first?.videoPath ?? ""

            var reasonParts: [String] = []
            if let theme = item.theme, !theme.isEmpty { reasonParts.append(theme) }
            if let reason = item.reason, !reason.isEmpty { reasonParts.append(reason) }
            let reason = reasonParts.joined(separator: " · ")

            for slice in slices {
                let bounds = resolveClipBounds(slice: slice, asrById: asrById)
                guard bounds.endMs - bounds.startMs >= Self.minSelectedClipDurationMs else { continue }

                let targetStart = timelineMs
                let targetEnd = timelineMs + (bounds.endMs - bounds.startMs)
                timelineMs = targetEnd + gapMs

                segments.append(
                    CutSegment(
                        scriptIndex: item.scriptIndex ?? index,
                        scriptText: slice.scriptText,
                        videoFile: item.videoFile,
                        videoPath: videoPath,
                        sourceStartMs: bounds.startMs,
                        sourceEndMs: bounds.endMs,
                        targetStartMs: targetStart,
                        targetEndMs: targetEnd,
                        confidence: item.confidence ?? 0.8,
                        reason: reason,
                        asrIds: slice.asrIds.isEmpty ? nil : slice.asrIds
                    )
                )
            }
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
        let asrById = Dictionary(uniqueKeysWithValues: allSegments.map { ($0.id, $0) })

        for asrSeg in allSegments {
            let duration = asrSeg.endMs - asrSeg.startMs
            guard duration >= 1200 else { continue }

            let slice = ClipSlice(
                asrIds: [asrSeg.id],
                sourceStartMs: asrSeg.startMs,
                sourceEndMs: asrSeg.endMs,
                scriptText: AsrTextCleaner.displayText(asrSeg.text)
            )
            let bounds = resolveClipBounds(slice: slice, asrById: asrById)
            let paddedDuration = bounds.endMs - bounds.startMs
            guard paddedDuration >= 800 else { continue }

            let targetStart = timelineMs
            let targetEnd = timelineMs + paddedDuration
            timelineMs = targetEnd + gapMs

            segments.append(
                CutSegment(
                    scriptIndex: segments.count,
                    scriptText: slice.scriptText,
                    videoFile: asrSeg.videoFile,
                    videoPath: pathByFile[asrSeg.videoFile] ?? "",
                    sourceStartMs: bounds.startMs,
                    sourceEndMs: bounds.endMs,
                    targetStartMs: targetStart,
                    targetEndMs: targetEnd,
                    confidence: 0.45,
                    reason: "ASR 顺序回退"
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

    private func resolveClipBounds(
        slice: ClipSlice,
        asrById: [Int: TranscriptSegment]
    ) -> (startMs: Double, endMs: Double) {
        let matched = slice.asrIds.compactMap { asrById[$0] }.sorted { $0.startMs < $1.startMs }
        guard let first = matched.first else {
            return (slice.sourceStartMs, slice.sourceEndMs)
        }

        if matched.count == 1 {
            let bounds = WordSpeechAnalyzer.clipBounds(for: first)
            return (bounds.startMs, bounds.endMs)
        }

        let startMs = matched
            .map { WordSpeechAnalyzer.clipBounds(for: $0).startMs }
            .min() ?? slice.sourceStartMs
        let endMs = matched
            .map { WordSpeechAnalyzer.clipBounds(for: $0).endMs }
            .max() ?? slice.sourceEndMs
        return (startMs, endMs)
    }

    private func buildClipSlices(
        for item: LLMCutPlanResponse.Segment,
        asrById: [Int: TranscriptSegment]
    ) -> [ClipSlice] {
        guard let ids = item.asrIds, !ids.isEmpty else {
            let text = item.spokenText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return [
                ClipSlice(
                    asrIds: [],
                    sourceStartMs: item.sourceStartMs,
                    sourceEndMs: item.sourceEndMs,
                    scriptText: text
                ),
            ]
        }

        return ids.compactMap { id in
            guard let asr = asrById[id] else { return nil }
            let spoken = item.spokenText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let scriptText = ids.count == 1 && !spoken.isEmpty
                ? spoken
                : AsrTextCleaner.displayText(asr.text)
            return ClipSlice(
                asrIds: [id],
                sourceStartMs: asr.startMs,
                sourceEndMs: asr.endMs,
                scriptText: scriptText
            )
        }
        .sorted { $0.sourceStartMs < $1.sourceStartMs }
    }
}
