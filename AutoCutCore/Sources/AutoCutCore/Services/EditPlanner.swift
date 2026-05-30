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
            let videoPath = pathByFile[item.videoFile] ?? transcripts.first?.videoPath ?? ""
            let defaultScriptText = scriptText(for: item, asrById: asrById)
            let matched = (item.asrIds ?? []).compactMap { asrById[$0] }
            let clipSpecs = expandedClipSpecs(
                for: item,
                matched: matched,
                asrById: asrById,
                defaultScriptText: defaultScriptText
            )

            var reasonParts: [String] = []
            if let theme = item.theme, !theme.isEmpty { reasonParts.append(theme) }
            if let reason = item.reason, !reason.isEmpty { reasonParts.append(reason) }
            let reason = reasonParts.joined(separator: " · ")

            for spec in clipSpecs {
                guard spec.endMs > spec.startMs else { continue }

                let duration = spec.endMs - spec.startMs
                let targetStart = timelineMs
                let targetEnd = timelineMs + duration
                timelineMs = targetEnd + gapMs

                segments.append(
                    CutSegment(
                        scriptIndex: item.scriptIndex ?? index,
                        scriptText: spec.scriptText,
                        videoFile: item.videoFile,
                        videoPath: videoPath,
                        sourceStartMs: spec.startMs,
                        sourceEndMs: spec.endMs,
                        targetStartMs: targetStart,
                        targetEndMs: targetEnd,
                        confidence: item.confidence ?? 0.8,
                        reason: reason,
                        asrIds: item.asrIds,
                        subtitlePhrases: subtitlePhrases(
                            scriptText: spec.scriptText,
                            words: spec.words,
                            clipStartMs: spec.startMs,
                            clipEndMs: spec.endMs
                        )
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

        for asrSeg in allSegments {
            let runs = asrSeg.clipRuns ?? [
                TranscriptClipRun(
                    startMs: asrSeg.startMs,
                    endMs: asrSeg.endMs,
                    text: asrSeg.text,
                    words: asrSeg.words
                ),
            ]

            for run in runs {
                let duration = run.endMs - run.startMs
                guard duration >= 1200 else { continue }

                let targetStart = timelineMs
                let targetEnd = timelineMs + duration
                timelineMs = targetEnd + gapMs

                segments.append(
                    CutSegment(
                        scriptIndex: segments.count,
                        scriptText: AsrTextCleaner.displayText(run.text),
                        videoFile: asrSeg.videoFile,
                        videoPath: pathByFile[asrSeg.videoFile] ?? "",
                        sourceStartMs: run.startMs,
                        sourceEndMs: run.endMs,
                        targetStartMs: targetStart,
                        targetEndMs: targetEnd,
                        confidence: 0.45,
                        reason: "ASR 顺序回退",
                        asrIds: [asrSeg.id],
                        subtitlePhrases: subtitlePhrases(
                            scriptText: AsrTextCleaner.displayText(run.text),
                            words: run.words,
                            clipStartMs: run.startMs,
                            clipEndMs: run.endMs
                        )
                    )
                )
            }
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

    private struct ExpandedClipSpec {
        let startMs: Double
        let endMs: Double
        let scriptText: String
        let words: [TranscriptWord]
    }

    private func expandedClipSpecs(
        for item: LLMCutPlanResponse.Segment,
        matched: [TranscriptSegment],
        asrById: [Int: TranscriptSegment],
        defaultScriptText: String
    ) -> [ExpandedClipSpec] {
        if matched.count == 1, let segment = matched.first, let runs = segment.clipRuns, runs.count > 1 {
            return runs.map {
                ExpandedClipSpec(
                    startMs: $0.startMs,
                    endMs: $0.endMs,
                    scriptText: AsrTextCleaner.displayText($0.text),
                    words: $0.words
                )
            }
        }

        let bounds = sourceBounds(for: item, asrById: asrById)
        return [
            ExpandedClipSpec(
                startMs: bounds.startMs,
                endMs: bounds.endMs,
                scriptText: defaultScriptText,
                words: words(in: matched, clipStartMs: bounds.startMs, clipEndMs: bounds.endMs)
            ),
        ]
    }

    private func words(
        in matched: [TranscriptSegment],
        clipStartMs: Double,
        clipEndMs: Double
    ) -> [TranscriptWord] {
        matched
            .sorted { $0.startMs < $1.startMs }
            .flatMap(\.words)
            .filter { $0.endMs >= clipStartMs && $0.startMs <= clipEndMs }
    }

    private func subtitlePhrases(
        scriptText: String,
        words: [TranscriptWord],
        clipStartMs: Double,
        clipEndMs: Double
    ) -> [SubtitlePhrase]? {
        SubtitlePhraseSplitter.phrases(
            scriptText: scriptText,
            words: words,
            clipStartMs: clipStartMs,
            clipEndMs: clipEndMs
        )
    }

    private func sourceBounds(
        for item: LLMCutPlanResponse.Segment,
        asrById: [Int: TranscriptSegment]
    ) -> (startMs: Double, endMs: Double) {
        let matched = (item.asrIds ?? []).compactMap { asrById[$0] }
        if matched.count == 1, let segment = matched.first {
            let asrStart = segment.startMs
            let asrEnd = segment.endMs
            let startMs = item.sourceStartMs
            let endMs = item.sourceEndMs
            if endMs > startMs {
                if startMs < asrStart || endMs > asrEnd {
                    return (asrStart, asrEnd)
                }
                return (startMs, endMs)
            }
            return (asrStart, asrEnd)
        }

        var startMs = item.sourceStartMs
        var endMs = item.sourceEndMs
        if endMs > startMs {
            return (startMs, endMs)
        }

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
