import Foundation

public struct ProcessingPipeline: Sendable {
    private let settings: AppSettings
    private let apiKey: String

    public init(settings: AppSettings, apiKey: String) {
        self.settings = settings
        self.apiKey = apiKey
    }

    public func align(
        transcripts: [VideoTranscript],
        logger: RunLogger? = nil,
        artifactStore: RunArtifactStore? = nil,
        onProgress: PipelineProgressHandler? = nil
    ) async throws -> AlignmentResult {
        let aligner = AlignmentService(settings: settings, apiKey: apiKey)
        let segmentRefiner = SegmentRefiner()
        let continuityValidator = TakeContinuityValidator()
        let transcriptRefiner = TranscriptRefiner()
        let planner = EditPlanner()

        let mode = CaptureMode.inferred(videoCount: transcripts.count)
        let asrSegmentCount = transcripts.reduce(0) { $0 + $1.segments.count }
        await logger?.log(
            level: .info,
            category: "pipeline",
            step: .llmAlign,
            message: "推断拍摄模式",
            metadata: [
                "captureMode": mode.rawValue,
                "videoCount": "\(transcripts.count)",
                "asrSegmentCount": "\(asrSegmentCount)",
            ]
        )

        do {
            let llmRaw = try await aligner.align(
                transcripts: transcripts,
                mode: mode,
                logger: logger,
                artifactStore: artifactStore,
                onProgress: onProgress
            )
            let llmRefined = segmentRefiner.refine(llmRaw, transcripts: transcripts)
            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .refineSegments,
                message: "SegmentRefiner 完成",
                metadata: [
                    "rawSegmentCount": "\(llmRaw.segments.count)",
                    "refinedSegmentCount": "\(llmRefined.segments.count)",
                    "discardedCount": "\(llmRefined.discarded?.count ?? 0)",
                ]
            )

            let continuity = continuityValidator.validate(llmRefined, transcripts: transcripts)
            if let store = artifactStore {
                _ = try? store.write(continuity.response, fileName: "04_llm_continuity.json")
            }
            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .refineSegments,
                message: "TakeContinuityValidator 完成",
                metadata: [
                    "segmentCount": "\(continuity.response.segments.count)",
                    "recoveredCount": "\(continuity.recoveries.count)",
                ]
            )

            let refinedTranscripts = transcriptRefiner.refine(transcripts)
            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .refineSegments,
                message: "TranscriptRefiner 完成",
                metadata: [
                    "incompleteTakeCount": "\(refinedTranscripts.incompleteTakeAsrIds.count)",
                ]
            )

            var plan = planner.buildCutPlan(
                llmResponse: continuity.response,
                transcripts: refinedTranscripts.transcripts,
                gapMs: 0
            )

            if plan.segments.isEmpty {
                await logger?.log(
                    level: .warn,
                    category: "pipeline",
                    step: .buildCutPlan,
                    message: "大模型方案无有效片段，回退 ASR 顺序"
                )
                plan = planner.fallbackPlanFromASR(
                    transcripts: refinedTranscripts.transcripts,
                    gapMs: 0
                )
                return AlignmentResult(
                    cutPlan: plan,
                    source: .asrFallback,
                    llmRawResponse: llmRaw,
                    llmRefinedResponse: llmRefined,
                    llmContinuityResponse: continuity.response,
                    fallbackReason: "大模型返回的方案无有效片段，已改用 ASR 顺序回退"
                )
            }

            let diagnostics = ClipDiagnosticsBuilder.build(
                plan: plan,
                transcripts: refinedTranscripts.transcripts,
                recoveries: continuity.recoveries,
                incompleteTakeAsrIds: refinedTranscripts.incompleteTakeAsrIds
            )
            if let store = artifactStore {
                _ = try? store.write(diagnostics, fileName: "06_clip_diagnostics.json")
            }

            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .buildCutPlan,
                message: "CutPlan 构建完成",
                metadata: [
                    "segmentCount": "\(plan.segments.count)",
                    "durationSeconds": String(format: "%.2f", plan.totalDurationMs / 1000),
                    "recoveredCount": "\(continuity.recoveries.count)",
                    "incompleteTakeCount": "\(refinedTranscripts.incompleteTakeAsrIds.count)",
                ]
            )

            return AlignmentResult(
                cutPlan: plan,
                source: .deepSeek,
                llmRawResponse: llmRaw,
                llmRefinedResponse: llmRefined,
                llmContinuityResponse: continuity.response,
                clipDiagnostics: diagnostics
            )
        } catch {
            await logger?.logError(
                step: .llmAlign,
                category: "pipeline",
                message: "大模型编排失败，回退 ASR 顺序",
                error: error
            )
            let refinedTranscripts = transcriptRefiner.refine(transcripts)
            let fallback = planner.fallbackPlanFromASR(
                transcripts: refinedTranscripts.transcripts,
                gapMs: 0
            )
            let diagnostics = ClipDiagnosticsBuilder.build(
                plan: fallback,
                transcripts: refinedTranscripts.transcripts
            )
            if let store = artifactStore {
                _ = try? store.write(diagnostics, fileName: "06_clip_diagnostics.json")
            }
            await logger?.log(
                level: .warn,
                category: "pipeline",
                step: .buildCutPlan,
                message: "ASR 回退方案已生成",
                metadata: ["segmentCount": "\(fallback.segments.count)"]
            )
            return AlignmentResult(
                cutPlan: fallback,
                source: .asrFallback,
                clipDiagnostics: diagnostics,
                fallbackReason: LLMRequestSupport.pipelineFallbackReason(for: error)
            )
        }
    }

    public func writeDraft(
        plan: CutPlan,
        draftName: String,
        templateURL: URL? = nil,
        logger: RunLogger? = nil
    ) async throws -> DraftWriter.WriteResult {
        let reader = VideoMetadataReader()
        var metadata: [String: VideoAssetMetadata] = [:]
        let paths = Set(plan.segments.map(\.videoPath))
        await logger?.log(
            level: .info,
            category: "draft",
            step: .writeDraft,
            message: "读取视频元数据",
            metadata: ["uniqueVideoCount": "\(paths.count)", "segmentCount": "\(plan.segments.count)"]
        )
        for path in paths {
            let url = URL(fileURLWithPath: path)
            metadata[path] = try await reader.read(url: url)
            if let meta = metadata[path] {
                await logger?.log(
                    level: .debug,
                    category: "draft",
                    step: .writeDraft,
                    message: "元数据 \(meta.fileName)",
                    metadata: [
                        "durationUs": "\(meta.durationUs)",
                        "width": "\(meta.width)",
                        "height": "\(meta.height)",
                        "hasAudio": "\(meta.hasAudio)",
                    ]
                )
            }
        }

        let writer = DraftWriter(settings: settings)
        await logger?.log(
            level: .info,
            category: "draft",
            step: .writeDraft,
            message: "写入剪映草稿",
            metadata: [
                "draftName": draftName,
                "jianyingPath": settings.jianyingDraftPath,
                "templateProvided": "\(templateURL != nil)",
            ]
        )
        let result = try writer.write(
            plan: plan,
            videoMetadata: metadata,
            draftName: draftName,
            templateURL: templateURL
        )
        await logger?.log(
            level: .info,
            category: "draft",
            step: .writeDraft,
            message: "草稿写入完成",
            metadata: [
                "draftFolder": result.draftFolder.path,
                "draftName": result.draftName,
            ]
        )
        return result
    }
}
