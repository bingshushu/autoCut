import AppKit
import AutoCutCore
import Foundation
import SwiftUI

@MainActor
final class MainViewModel: ObservableObject {
    @Published var projects: [DraftProject] = []
    @Published var selectedProjectID: UUID?
    @Published var showSettings: Bool = false

    private let settingsStore: SettingsStore
    private let transcriptionService: TranscriptionService
    private var artifactStores: [UUID: RunArtifactStore] = [:]
    private var runLoggers: [UUID: RunLogger] = [:]
    private var runningTasks: [UUID: Task<Void, Never>] = [:]

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        self.transcriptionService = TranscriptionService(appSettings: settingsStore.settings)
        let initial = Self.makeSampleProject()
        projects = [initial]
        selectedProjectID = initial.id
        startAsrPrewarm()
    }

    private func startAsrPrewarm() {
        Task {
            await syncTranscriptionConfiguration()
            try? await transcriptionService.prewarm()
        }
    }

    private func syncTranscriptionConfiguration() async {
        await transcriptionService.updateConfiguration(appSettings: settingsStore.settings)
    }

    var selectedProject: DraftProject? {
        guard let selectedProjectID else { return nil }
        return project(id: selectedProjectID)
    }

    var runningProjectCount: Int {
        projects.filter(\.isRunning).count
    }

    func project(id: UUID) -> DraftProject? {
        projects.first { $0.id == id }
    }

    func selectProject(_ id: UUID) {
        selectedProjectID = id
    }

    func createProject() {
        let project = DraftProject(
            draftName: "autoCut_\(Self.dateString())"
        )
        projects.insert(project, at: 0)
        selectedProjectID = project.id
    }

    func duplicateProject(_ id: UUID) {
        guard let source = project(id: id) else { return }
        let copy = DraftProject(
            draftName: source.draftName + "_副本",
            videos: source.videos
        )
        projects.insert(copy, at: 0)
        selectedProjectID = copy.id
    }

    func deleteProject(_ id: UUID) {
        guard projects.count > 1 else { return }
        runningTasks[id]?.cancel()
        runningTasks[id] = nil
        artifactStores[id] = nil
        runLoggers[id] = nil
        projects.removeAll { $0.id == id }
        if selectedProjectID == id {
            selectedProjectID = projects.first?.id
        }
    }

    func binding<Value>(
        for keyPath: WritableKeyPath<DraftProject, Value>,
        default defaultValue: Value
    ) -> Binding<Value> {
        Binding(
            get: { [weak self] in
                guard let self, let id = selectedProjectID, let project = project(id: id) else {
                    return defaultValue
                }
                return project[keyPath: keyPath]
            },
            set: { [weak self] newValue in
                guard let self, let id = selectedProjectID else { return }
                updateProject(id) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    func bindingOptional<Value>(
        for keyPath: WritableKeyPath<DraftProject, Value?>
    ) -> Binding<Value?> {
        Binding(
            get: { [weak self] in
                guard let self, let id = selectedProjectID, let project = project(id: id) else {
                    return nil
                }
                return project[keyPath: keyPath]
            },
            set: { [weak self] newValue in
                guard let self, let id = selectedProjectID else { return }
                updateProject(id) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    func addVideos(from urls: [URL]) {
        guard let id = selectedProjectID else { return }
        updateProject(id) { project in
            var nextOrder = (project.videos.map(\.sortOrder).max() ?? -1) + 1
            for url in urls {
                guard isVideoURL(url) else { continue }
                if project.videos.contains(where: { $0.url == url }) { continue }
                project.videos.append(VideoInput(url: url, sortOrder: nextOrder))
                nextOrder += 1
            }
        }
    }

    func removeVideo(_ video: VideoInput) {
        guard let id = selectedProjectID else { return }
        updateProject(id) { $0.videos.removeAll { $0.id == video.id } }
    }

    func moveVideo(from source: IndexSet, to destination: Int) {
        guard let id = selectedProjectID else { return }
        updateProject(id) { project in
            var sorted = project.videos.sorted { $0.sortOrder < $1.sortOrder }
            sorted.move(fromOffsets: source, toOffset: destination)
            for index in sorted.indices {
                sorted[index].sortOrder = index
            }
            project.videos = sorted
        }
    }

    func generateCutPlan(for projectID: UUID? = nil) {
        let id = projectID ?? selectedProjectID
        guard let id, var project = project(id: id) else { return }

        guard !project.isRunning else { return }
        guard !project.videos.isEmpty else {
            updateProject(id) { $0.errorMessage = AutoCutError.noVideos.localizedDescription }
            return
        }
        guard !settingsStore.apiKey.isEmpty else {
            updateProject(id) { $0.errorMessage = AutoCutError.missingAPIKey.localizedDescription }
            showSettings = true
            return
        }

        project.cutPlan = nil
        project.alignmentSource = nil
        project.errorMessage = nil
        project.isRunning = true
        project.pipelineSteps = PipelineStepID.uploadVideoSteps.map { PipelineStepReport(id: $0, status: .pending) }
        project.expandedStepID = nil
        replaceProject(project)

        runningTasks[id]?.cancel()
        runningTasks[id] = Task { [weak self] in
            await self?.runGeneration(for: id)
            await self?.finishRunning(id)
        }
    }

    func openInJianying(for projectID: UUID? = nil) {
        let id = projectID ?? selectedProjectID
        guard let id, let folder = project(id: id)?.lastDraftFolder else { return }
        NSWorkspace.shared.open(folder)
    }

    func openRunArtifactsFolder(for projectID: UUID? = nil) {
        let id = projectID ?? selectedProjectID
        guard let id, let folder = project(id: id)?.runArtifactsFolder else { return }
        NSWorkspace.shared.open(folder)
    }

    func openRunLog(for projectID: UUID? = nil) {
        let id = projectID ?? selectedProjectID
        guard let id, let folder = project(id: id)?.runArtifactsFolder else { return }
        let logURL = folder.appendingPathComponent(RunLogger.textLogFileName)
        if FileManager.default.fileExists(atPath: logURL.path) {
            NSWorkspace.shared.open(logURL)
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    func revealArtifact(for step: PipelineStepReport, projectID: UUID? = nil) {
        let id = projectID ?? selectedProjectID
        guard let id, let folder = project(id: id)?.runArtifactsFolder,
              let url = step.artifactURL(in: folder) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func dismissError(for projectID: UUID? = nil) {
        let id = projectID ?? selectedProjectID
        guard let id else { return }
        updateProject(id) { $0.errorMessage = nil }
    }

    private func finishRunning(_ id: UUID) {
        runningTasks[id] = nil
        updateProject(id) { $0.isRunning = false }
    }

    private func runGeneration(for projectID: UUID) async {
        await syncTranscriptionConfiguration()

        let pipelineSettings = settingsStore.settings
        guard let snapshot = project(id: projectID) else { return }

        do {
            let runFolder = try RunArtifactStore.createRunFolder(
                draftName: snapshot.draftName.isEmpty ? "autoCut_\(Self.dateString())" : snapshot.draftName
            )
            let store = RunArtifactStore(runFolder: runFolder)
            let logger = try RunLogger(runFolder: runFolder)
            artifactStores[projectID] = store
            runLoggers[projectID] = logger
            updateProject(projectID) { $0.runArtifactsFolder = runFolder }

            let sortedVideos = snapshot.videos.sorted { $0.sortOrder < $1.sortOrder }
            let captureMode = CaptureMode.inferred(videoCount: sortedVideos.count)
            await logger.logRunStart(context: RunContext(
                draftName: snapshot.draftName,
                projectID: projectID.uuidString,
                deepSeekModel: settingsStore.settings.deepSeekModel,
                deepSeekBaseURL: settingsStore.settings.deepSeekBaseURL,
                videoCount: sortedVideos.count,
                videoFiles: sortedVideos.map(\.url.path),
                captureMode: captureMode
            ))

            updateProject(projectID) {
                $0.stage = .transcribing
                $0.progressMessage = "正在转写视频口播（ASR）…"
            }
            updateStep(projectID, .transcribe, status: .running, summary: "准备 ASR 转写…", progress: 0)

            let progressHandler: PipelineProgressHandler = { [weak self] event in
                Task { @MainActor in
                    self?.applyProgressEvent(projectID: projectID, event: event)
                }
            }

            let transcribeResult = try await transcriptionService.transcribeAll(
                videos: sortedVideos,
                onProgress: progressHandler
            )
            let allTranscripts = transcribeResult.transcripts
            let pipeline = ProcessingPipeline(settings: pipelineSettings, apiKey: settingsStore.apiKey)
            updateProject(projectID) { $0.transcripts = allTranscripts }

            let segmentCount = allTranscripts.reduce(0) { $0 + $1.segments.count }
            let rawSegmentCount = transcribeResult.rawTranscripts.reduce(0) { $0 + $1.segments.count }
            let modeLabel = captureMode == .singleLongTake ? "单条长视频" : "多条独立片段"
            let asrEngineSummary = Self.asrEngineSummary(transcribeResult.asrEnginesUsed)
            _ = try store.write(transcribeResult.rawTranscripts, fileName: "02_transcripts_asr_raw.json")
            if !transcribeResult.paraformerRawDumps.isEmpty {
                _ = try store.write(transcribeResult.paraformerRawDumps, fileName: "02a_paraformer_raw.json")
            }
            _ = try store.write(allTranscripts, fileName: "02_transcripts.json")
            await logger.log(
                level: .info,
                category: "asr",
                step: .transcribe,
                message: "转写全部完成",
                metadata: [
                    "videoCount": "\(allTranscripts.count)",
                    "segmentCount": "\(segmentCount)",
                    "captureMode": captureMode.rawValue,
                    "asrEngines": asrEngineSummary,
                ]
            )
            updateStep(
                projectID,
                .transcribe,
                status: .completed,
                summary: "\(allTranscripts.count) 个视频（\(modeLabel)），共 \(rawSegmentCount) 段 ASR（\(asrEngineSummary)）",
                detail: transcriptPreview(transcribeResult.rawTranscripts),
                artifactFileName: "02_transcripts_asr_raw.json",
                progress: 1
            )

            if transcribeResult.alignmentApplied {
                updateStep(
                    projectID,
                    .refineTimestamps,
                    status: .completed,
                    summary: "fa-zh 对齐完成，\(segmentCount) 段",
                    detail: transcriptPreview(allTranscripts),
                    artifactFileName: "02_transcripts.json",
                    progress: 1
                )
            } else {
                updateStep(
                    projectID,
                    .refineTimestamps,
                    status: .skipped,
                    summary: "未启用对齐服务，使用 ASR 原始时间戳",
                    detail: settingsStore.settings.forcedAlignMode == .off
                        ? "可在设置中开启 fa-zh 对齐"
                        : "请运行 ./scripts/services.sh 并启动 9848 服务",
                    progress: 1
                )
            }

            updateProject(projectID) {
                $0.stage = .aligning
                $0.progressMessage = "正在用大模型筛选 ASR 口播…"
            }
            updateStep(projectID, .llmAlign, status: .running, summary: "连接 DeepSeek API…")
            appendSubstep(projectID, .llmAlign, "发送 ASR 给 \(settingsStore.settings.deepSeekModel) 去重筛选")

            let llmProgressHandler: PipelineProgressHandler = { [weak self] event in
                Task { @MainActor in
                    self?.applyProgressEvent(projectID: projectID, event: event)
                }
            }

            let alignment = try await pipeline.align(
                transcripts: allTranscripts,
                logger: logger,
                artifactStore: store,
                onProgress: llmProgressHandler
            )
            updateProject(projectID) { $0.alignmentSource = alignment.source }

            if let llmRaw = alignment.llmRawResponse {
                _ = try store.write(llmRaw, fileName: "03_llm_raw.json")
            }
            if let llmRefined = alignment.llmRefinedResponse {
                _ = try store.write(llmRefined, fileName: "04_llm_refined.json")
            }

            let llmSummary: String
            let llmDetail: String
            switch alignment.source {
            case .deepSeek:
                let segmentCount = alignment.llmRawResponse?.segments.count ?? 0
                llmSummary = "DeepSeek 返回 \(segmentCount) 段"
                var lines: [String] = []
                let discardedCount = alignment.llmRawResponse?.discarded?.count ?? 0
                if discardedCount > 0 {
                    lines.append("大模型选片完成，\(discardedCount) 段重拍/重复口播写入 discarded")
                } else {
                    lines.append("已成功调用大模型选片")
                }
                if let raw = alignment.llmRawResponse, !raw.segments.isEmpty {
                    lines.append(llmSegmentPreview(raw, limit: raw.segments.count))
                }
                llmDetail = lines.joined(separator: "\n\n")
            case .asrFallback:
                llmSummary = "大模型未生效，已回退 ASR"
                llmDetail = alignment.fallbackReason ?? "未知原因，已按 ASR 顺序生成剪辑方案"
            }

            updateStep(
                projectID,
                .llmAlign,
                status: alignment.source == .deepSeek ? .completed : .skipped,
                summary: llmSummary,
                detail: llmDetail,
                artifactFileName: alignment.llmRawResponse == nil ? nil : "03_llm_raw.json"
            )

            updateStep(
                projectID,
                .refineSegments,
                status: alignment.llmRefinedResponse == nil ? .skipped : .completed,
                summary: alignment.llmRefinedResponse == nil
                    ? "跳过大模型精修"
                    : "精修后 \(alignment.llmRefinedResponse?.segments.count ?? 0) 段",
                detail: alignment.llmRefinedResponse == nil
                    ? "ASR 回退模式无需精修"
                    : llmSegmentPreview(alignment.llmRefinedResponse),
                artifactFileName: alignment.llmRefinedResponse == nil ? nil : "04_llm_refined.json"
            )

            updateProject(projectID) { $0.stage = .planning }
            updateStep(projectID, .buildCutPlan, status: .running, summary: "构建剪辑方案…")
            _ = try store.write(alignment.cutPlan, fileName: "05_cut_plan.json")
            updateStep(
                projectID,
                .buildCutPlan,
                status: .completed,
                summary: "\(alignment.cutPlan.segments.count) 段，成片约 \(String(format: "%.1f", alignment.cutPlan.totalDurationMs / 1000)) 秒",
                detail: cutPlanPreview(alignment.cutPlan),
                artifactFileName: "05_cut_plan.json"
            )
            if alignment.clipDiagnostics != nil {
                appendSubstep(projectID, .buildCutPlan, "clip 诊断已写入 06_clip_diagnostics.json")
            }

            let steps = project(id: projectID)?.pipelineSteps ?? []
            _ = try store.writeManifest(
                draftName: snapshot.draftName,
                videoCount: allTranscripts.count,
                alignmentSource: alignment.source,
                steps: steps
            )

            await logger.log(
                level: .info,
                category: "run",
                message: "剪辑方案生成完成",
                metadata: [
                    "alignmentSource": alignment.source.rawValue,
                    "segmentCount": "\(alignment.cutPlan.segments.count)",
                    "runFolder": runFolder.path,
                ]
            )
            updateProject(projectID) {
                $0.cutPlan = alignment.cutPlan
                $0.alignmentSource = alignment.source
                $0.progressMessage = "正在写入剪映草稿…"
            }
            await runWriteDraft(for: projectID)
        } catch {
            if Task.isCancelled { return }
            if let logger = runLoggers[projectID] {
                await logger.logError(
                    step: project(id: projectID)?.pipelineSteps.first(where: { $0.status == .running })?.id,
                    category: "run",
                    message: "生成流程失败",
                    error: error
                )
            }
            updateProject(projectID) {
                $0.stage = .failed
                $0.errorMessage = error.localizedDescription
                $0.progressMessage = ""
            }
            markRunningStepFailed(projectID, error.localizedDescription)
        }
    }

    private func runWriteDraft(for projectID: UUID) async {
        guard var snapshot = project(id: projectID), var plan = snapshot.cutPlan else { return }

        updateProject(projectID) {
            $0.errorMessage = nil
            $0.isRunning = true
        }

        let planner = EditPlanner()
        plan = planner.applyTimeline(from: plan, gapMs: 0)
        updateProject(projectID) { $0.cutPlan = plan }

        let pipeline = ProcessingPipeline(settings: settingsStore.settings, apiKey: settingsStore.apiKey)
        do {
            updateProject(projectID) {
                $0.stage = .writingDraft
                $0.progressMessage = "正在写入剪映草稿…"
            }
            updateStep(projectID, .writeDraft, status: .running, summary: "写入剪映草稿…")

            if let store = artifactStores[projectID] {
                _ = try store.write(plan, fileName: "06_cut_plan_final.json")
            }

            let result = try await pipeline.writeDraft(
                plan: plan,
                draftName: snapshot.draftName.isEmpty ? "autoCut_\(Self.dateString())" : snapshot.draftName,
                templateURL: settingsStore.bundledTemplateURL,
                logger: runLoggers[projectID]
            )
            updateProject(projectID) { $0.lastDraftFolder = result.draftFolder }

            if let store = artifactStores[projectID] {
                let draftSummary: [String: String] = [
                    "draftName": result.draftName,
                    "draftFolder": result.draftFolder.path,
                    "segmentCount": "\(plan.segments.count)",
                    "durationSeconds": String(format: "%.2f", plan.totalDurationMs / 1000),
                ]
                _ = try store.write(draftSummary, fileName: "07_draft_result.json")
                let steps = project(id: projectID)?.pipelineSteps ?? []
                _ = try store.writeManifest(
                    draftName: snapshot.draftName,
                    videoCount: snapshot.videos.count,
                    alignmentSource: snapshot.alignmentSource,
                    steps: steps
                )
            }

            updateStep(
                projectID,
                .writeDraft,
                status: .completed,
                summary: "草稿已写入 \(result.draftName)",
                detail: result.draftFolder.path,
                artifactFileName: "07_draft_result.json"
            )

            updateProject(projectID) {
                $0.stage = .completed
                $0.progressMessage = "草稿已生成：\(result.draftName)"
            }
            if let logger = runLoggers[projectID] {
                await logger.log(
                    level: .info,
                    category: "run",
                    step: .writeDraft,
                    message: "全流程完成",
                    metadata: ["draftFolder": result.draftFolder.path]
                )
            }
        } catch {
            if Task.isCancelled { return }
            if let logger = runLoggers[projectID] {
                await logger.logError(step: .writeDraft, category: "run", message: "写入草稿失败", error: error)
            }
            updateProject(projectID) {
                $0.stage = .failed
                $0.errorMessage = error.localizedDescription
            }
            markRunningStepFailed(projectID, error.localizedDescription)
        }
    }

    private func updateProject(_ id: UUID, _ update: (inout DraftProject) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        var project = projects[index]
        update(&project)
        projects[index] = project
    }

    private func replaceProject(_ project: DraftProject) {
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else { return }
        projects[index] = project
    }

    private func updateStep(
        _ projectID: UUID,
        _ stepID: PipelineStepID,
        status: PipelineStepStatus,
        summary: String,
        detail: String? = nil,
        artifactFileName: String? = nil,
        progress: Double? = nil
    ) {
        updateProject(projectID) { project in
            guard let index = project.pipelineSteps.firstIndex(where: { $0.id == stepID }) else { return }
            var step = project.pipelineSteps[index]
            if status == .running, step.startedAt == nil {
                step.startedAt = Date()
            }
            if status == .completed || status == .skipped || status == .failed {
                step.finishedAt = Date()
                if status == .completed { step.progress = progress ?? 1 }
            }
            step.status = status
            step.summary = summary
            if let detail { step.detail = detail }
            if let artifactFileName { step.artifactFileName = artifactFileName }
            if let progress, status == .running { step.progress = progress }
            project.pipelineSteps[index] = step
            if status == .running {
                project.expandedStepID = stepID
            }
        }
        logStep(projectID, stepID, status: status, summary: summary, detail: detail, artifactFileName: artifactFileName, progress: progress)
    }

    private func logStep(
        _ projectID: UUID,
        _ stepID: PipelineStepID,
        status: PipelineStepStatus,
        summary: String,
        detail: String? = nil,
        artifactFileName: String? = nil,
        progress: Double? = nil
    ) {
        guard let logger = runLoggers[projectID] else { return }
        Task {
            await logger.logStepTransition(
                step: stepID,
                status: status,
                summary: summary,
                detail: detail,
                progress: progress
            )
            if let artifactFileName {
                await logger.log(
                    level: .debug,
                    category: "artifact",
                    step: stepID,
                    message: "产物文件",
                    metadata: ["fileName": artifactFileName]
                )
            }
        }
    }

    private func applyProgressEvent(projectID: UUID, event: PipelineProgressEvent) {
        if let logger = runLoggers[projectID] {
            Task { await logger.logProgress(event) }
        }
        updateProject(projectID) { project in
            project.progressMessage = event.summary
            switch event.stepID {
            case .transcribe:
                project.stage = .transcribing
            case .refineTimestamps:
                project.stage = .transcribing
            case .llmAlign, .refineSegments:
                project.stage = .aligning
            case .buildCutPlan:
                project.stage = .planning
            case .writeDraft:
                project.stage = .writingDraft
            }
            guard let index = project.pipelineSteps.firstIndex(where: { $0.id == event.stepID }) else { return }
            var step = project.pipelineSteps[index]
            if step.status == .pending {
                step.status = .running
                step.startedAt = Date()
            }
            step.summary = event.summary
            if let progress = event.progress {
                step.progress = min(1, max(0, progress))
            }
            let logMessage = {
                let line = event.logLine?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !line.isEmpty { return line }
                return event.summary
            }()
            if !logMessage.isEmpty, step.substeps.last?.message != logMessage {
                step.substeps.append(PipelineSubstep(message: logMessage))
                if step.substeps.count > 80 {
                    step.substeps.removeFirst(step.substeps.count - 80)
                }
            }
            project.pipelineSteps[index] = step
            project.expandedStepID = event.stepID
        }
    }

    private func appendSubstep(_ projectID: UUID, _ stepID: PipelineStepID, _ message: String) {
        if let logger = runLoggers[projectID] {
            Task {
                await logger.log(
                    level: .debug,
                    category: "ui",
                    step: stepID,
                    message: message
                )
            }
        }
        updateProject(projectID) { project in
            guard let index = project.pipelineSteps.firstIndex(where: { $0.id == stepID }) else { return }
            project.pipelineSteps[index].substeps.append(PipelineSubstep(message: message))
            if project.pipelineSteps[index].substeps.count > 80 {
                project.pipelineSteps[index].substeps.removeFirst(
                    project.pipelineSteps[index].substeps.count - 80
                )
            }
        }
    }

    private func markRunningStepFailed(_ projectID: UUID, _ message: String) {
        updateProject(projectID) { project in
            if let index = project.pipelineSteps.firstIndex(where: { $0.status == .running }) {
                var step = project.pipelineSteps[index]
                step.status = .failed
                step.summary = "失败"
                step.detail = message
                step.finishedAt = Date()
                project.pipelineSteps[index] = step
                logStep(projectID, step.id, status: .failed, summary: "失败", detail: message)
            }
        }
    }

    private static func makeSampleProject() -> DraftProject {
        DraftProject(
            draftName: "autoCut_\(dateString())"
        )
    }

    private func transcriptPreview(_ transcripts: [VideoTranscript]) -> String {
        transcripts.flatMap(\.segments).prefix(12).map { segment in
            let start = String(format: "%.1f", segment.startMs / 1000)
            let end = String(format: "%.1f", segment.endMs / 1000)
            return "[\(start)-\(end)s] \(segment.text)"
        }.joined(separator: "\n")
    }

    private func llmSegmentPreview(_ response: LLMCutPlanResponse?, limit: Int = 12) -> String {
        guard let response else { return "" }
        return response.segments.prefix(limit).map { segment in
            let start = String(format: "%.1f", segment.sourceStartMs / 1000)
            let end = String(format: "%.1f", segment.sourceEndMs / 1000)
            let spoken = segment.spokenText ?? ""
            let indexLabel = segment.scriptIndex.map { "主题\($0)" } ?? "段"
            return "[\(indexLabel) \(start)-\(end)s] \(spoken)"
        }.joined(separator: "\n")
    }

    private func cutPlanPreview(_ plan: CutPlan) -> String {
        plan.segments.enumerated().map { index, segment in
            let srcStart = String(format: "%.1f", segment.sourceStartMs / 1000)
            let srcEnd = String(format: "%.1f", segment.sourceEndMs / 1000)
            return "\(index + 1). [源 \(srcStart)-\(srcEnd)s] \(segment.scriptText)"
        }.joined(separator: "\n")
    }

    private func isVideoURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["mov", "mp4", "m4v", "avi", "mkv"].contains(ext)
    }

    private static func asrEngineSummary(_ engines: [String]) -> String {
        let unique = Array(Set(engines)).sorted()
        if unique.isEmpty {
            return "unknown"
        }
        if unique.count == 1 {
            return unique[0]
        }
        return unique.joined(separator: "+")
    }

    private static func dateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMdd_HHmm"
        return formatter.string(from: Date())
    }
}
