import Foundation

public enum PipelineStepID: String, Codable, CaseIterable, Sendable {
    case transcribe
    case refineTimestamps
    case llmAlign
    case buildCutPlan
    case writeDraft

    public var title: String {
        switch self {
        case .transcribe: return "Paraformer 口播转写"
        case .refineTimestamps: return "时间戳对齐"
        case .llmAlign: return "DeepSeek 字幕选片"
        case .buildCutPlan: return "生成剪辑方案"
        case .writeDraft: return "写入剪映草稿"
        }
    }

    public static let uploadVideoSteps: [PipelineStepID] = [
        .transcribe, .refineTimestamps, .llmAlign, .buildCutPlan, .writeDraft,
    ]
}

public enum PipelineStepStatus: String, Codable, Sendable {
    case pending
    case running
    case completed
    case skipped
    case failed
}

public enum AlignmentSource: String, Codable, Sendable {
    case deepSeek
    case asrFallback

    public var displayName: String {
        switch self {
        case .deepSeek: return "DeepSeek 大模型"
        case .asrFallback: return "ASR 顺序回退"
        }
    }
}

public struct PipelineSubstep: Identifiable, Codable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let message: String

    public init(id: UUID = UUID(), message: String, timestamp: Date = Date()) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
    }
}

public struct PipelineStepReport: Identifiable, Sendable {
    public let id: PipelineStepID
    public var status: PipelineStepStatus
    public var summary: String
    public var detail: String?
    public var artifactFileName: String?
    public var startedAt: Date?
    public var finishedAt: Date?
    /// 0...1，nil 表示不确定进度（仅显示转圈）
    public var progress: Double?
    public var substeps: [PipelineSubstep]

    public var title: String { id.title }

    public init(
        id: PipelineStepID,
        status: PipelineStepStatus = .pending,
        summary: String = "",
        detail: String? = nil,
        artifactFileName: String? = nil,
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        progress: Double? = nil,
        substeps: [PipelineSubstep] = []
    ) {
        self.id = id
        self.status = status
        self.summary = summary
        self.detail = detail
        self.artifactFileName = artifactFileName
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.progress = progress
        self.substeps = substeps
    }

    public func artifactURL(in runFolder: URL) -> URL? {
        guard let artifactFileName else { return nil }
        return runFolder.appendingPathComponent(artifactFileName)
    }
}

public struct AlignmentResult: Sendable {
    public let cutPlan: CutPlan
    public let source: AlignmentSource
    public let llmRawResponse: LLMCutPlanResponse?
    public let llmContinuityResponse: LLMCutPlanResponse?
    public let llmRepairResponse: LLMTranscriptRepairResponse?
    public let repairedTranscripts: [VideoTranscript]?
    public let repairDiscardedIds: Set<Int>
    public let clipDiagnostics: ClipDiagnosticsReport?
    public let fallbackReason: String?

    public init(
        cutPlan: CutPlan,
        source: AlignmentSource,
        llmRawResponse: LLMCutPlanResponse? = nil,
        llmContinuityResponse: LLMCutPlanResponse? = nil,
        llmRepairResponse: LLMTranscriptRepairResponse? = nil,
        repairedTranscripts: [VideoTranscript]? = nil,
        repairDiscardedIds: Set<Int> = [],
        clipDiagnostics: ClipDiagnosticsReport? = nil,
        fallbackReason: String? = nil
    ) {
        self.cutPlan = cutPlan
        self.source = source
        self.llmRawResponse = llmRawResponse
        self.llmContinuityResponse = llmContinuityResponse
        self.llmRepairResponse = llmRepairResponse
        self.repairedTranscripts = repairedTranscripts
        self.repairDiscardedIds = repairDiscardedIds
        self.clipDiagnostics = clipDiagnostics
        self.fallbackReason = fallbackReason
    }
}

public struct RunManifest: Codable, Sendable {
    public let draftName: String
    public let createdAt: Date
    public let videoCount: Int
    public let alignmentSource: AlignmentSource?
    public let steps: [RunManifestStep]
    public let logFiles: [String]

    public init(
        draftName: String,
        createdAt: Date,
        videoCount: Int,
        alignmentSource: AlignmentSource?,
        steps: [RunManifestStep],
        logFiles: [String] = [RunLogger.textLogFileName, RunLogger.jsonlLogFileName]
    ) {
        self.draftName = draftName
        self.createdAt = createdAt
        self.videoCount = videoCount
        self.alignmentSource = alignmentSource
        self.steps = steps
        self.logFiles = logFiles
    }
}

public struct RunManifestStep: Codable, Sendable {
    public let id: PipelineStepID
    public let status: PipelineStepStatus
    public let summary: String
    public let detail: String?
    public let artifactFileName: String?

    public init(from report: PipelineStepReport) {
        id = report.id
        status = report.status
        summary = report.summary
        detail = report.detail
        artifactFileName = report.artifactFileName
    }
}
