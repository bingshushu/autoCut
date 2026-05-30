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
        let planner = EditPlanner()
        let repairService = TranscriptSpeechRepairService(settings: settings, apiKey: apiKey)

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

        var transcriptsForSelection = transcripts
        var repairResponse: LLMTranscriptRepairResponse?
        var repairDiscardedIds = Set<Int>()

        do {
            onProgress?(
                PipelineProgressEvent(
                    stepID: .llmAlign,
                    summary: "句内修复…",
                    category: "deepseek",
                    logLine: "POST DeepSeek 句内修复"
                )
            )
            repairResponse = try await repairService.repair(
                transcripts: transcripts,
                logger: logger,
                artifactStore: artifactStore,
                onProgress: onProgress
            )
            let repairResult = TranscriptSpeechRepairApplier.apply(repairResponse!, to: transcripts)
            transcriptsForSelection = repairResult.transcripts
            repairDiscardedIds = repairResult.discardedRepairIds
            if let store = artifactStore {
                _ = try? store.write(transcriptsForSelection, fileName: "02b_transcripts_repaired.json")
            }
            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .llmAlign,
                message: "句内修复已应用",
                metadata: [
                    "repairCount": "\(repairResponse?.repairs.count ?? 0)",
                    "discardedByRepair": "\(repairDiscardedIds.count)",
                    "segmentCountAfterRepair": "\(transcriptsForSelection.reduce(0) { $0 + $1.segments.count })",
                ]
            )
        } catch {
            await logger?.log(
                level: .warn,
                category: "pipeline",
                step: .llmAlign,
                message: "句内修复失败，继续使用原始 transcript",
                detail: error.localizedDescription
            )
        }

        do {
            let llmRaw = try await aligner.align(
                transcripts: transcriptsForSelection,
                mode: mode,
                logger: logger,
                artifactStore: artifactStore,
                onProgress: onProgress
            )
            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .llmAlign,
                message: "LLM 选片完成",
                metadata: [
                    "segmentCount": "\(llmRaw.segments.count)",
                    "discardedCount": "\(llmRaw.discarded?.count ?? 0)",
                ]
            )

            var plan = planner.buildCutPlan(
                llmResponse: llmRaw,
                transcripts: transcriptsForSelection,
                gapMs: 0
            )

            if plan.segments.isEmpty {
                await logger?.log(
                    level: .warn,
                    category: "pipeline",
                    step: .buildCutPlan,
                    message: "大模型方案无有效片段，回退 ASR 顺序"
                )
                plan = planner.fallbackPlanFromASR(transcripts: transcriptsForSelection, gapMs: 0)
                return AlignmentResult(
                    cutPlan: plan,
                    source: .asrFallback,
                    llmRawResponse: llmRaw,
                    llmRepairResponse: repairResponse,
                    repairedTranscripts: transcriptsForSelection,
                    repairDiscardedIds: repairDiscardedIds,
                    fallbackReason: "大模型返回的方案无有效片段，已改用 ASR 顺序回退"
                )
            }

            await logger?.log(
                level: .info,
                category: "pipeline",
                step: .buildCutPlan,
                message: "CutPlan 构建完成（沿用 LLM 选片）",
                metadata: [
                    "segmentCount": "\(plan.segments.count)",
                    "durationSeconds": String(format: "%.2f", plan.totalDurationMs / 1000),
                ]
            )

            return AlignmentResult(
                cutPlan: plan,
                source: .deepSeek,
                llmRawResponse: llmRaw,
                llmRepairResponse: repairResponse,
                repairedTranscripts: transcriptsForSelection,
                repairDiscardedIds: repairDiscardedIds
            )
        } catch {
            await logger?.logError(
                step: .llmAlign,
                category: "pipeline",
                message: "大模型编排失败，回退 ASR 顺序",
                error: error
            )
            let fallback = planner.fallbackPlanFromASR(transcripts: transcriptsForSelection, gapMs: 0)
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
                llmRepairResponse: repairResponse,
                repairedTranscripts: transcriptsForSelection,
                repairDiscardedIds: repairDiscardedIds,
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
