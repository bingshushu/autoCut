import AutoCutCore
import Foundation

struct DraftProject: Identifiable {
    let id: UUID
    var draftName: String
    var videos: [VideoInput]
    var stage: ProcessingStage
    var progressMessage: String
    var errorMessage: String?
    var cutPlan: CutPlan?
    var transcripts: [VideoTranscript]
    var lastDraftFolder: URL?
    var pipelineSteps: [PipelineStepReport]
    var runArtifactsFolder: URL?
    var alignmentSource: AlignmentSource?
    var expandedStepID: PipelineStepID?
    var isRunning: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        draftName: String = "",
        videos: [VideoInput] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.draftName = draftName
        self.videos = videos
        self.stage = .idle
        self.progressMessage = ""
        self.errorMessage = nil
        self.cutPlan = nil
        self.transcripts = []
        self.lastDraftFolder = nil
        self.pipelineSteps = PipelineStepID.uploadVideoSteps.map { PipelineStepReport(id: $0, status: .pending) }
        self.runArtifactsFolder = nil
        self.alignmentSource = nil
        self.expandedStepID = nil
        self.isRunning = false
        self.createdAt = createdAt
    }

    var statusLabel: String {
        if isRunning { return stageLabel }
        switch stage {
        case .completed where lastDraftFolder != nil:
            return "已写入剪映"
        case .failed:
            return "失败"
        default:
            return "就绪"
        }
    }

    private var stageLabel: String {
        switch stage {
        case .idle: return "就绪"
        case .transcribing: return "转写中"
        case .aligning: return "筛选编排中"
        case .planning: return "规划中"
        case .writingDraft: return "写入草稿"
        case .completed: return "完成"
        case .failed: return "失败"
        }
    }
}
