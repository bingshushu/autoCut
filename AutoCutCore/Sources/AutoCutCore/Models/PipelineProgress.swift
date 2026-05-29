import Foundation

/// 流水线步骤进度回调（可从 actor / 后台 Task 调用）
public struct PipelineProgressEvent: Sendable {
    public let stepID: PipelineStepID
    public let level: RunLogLevel
    public let category: String
    public let summary: String
    public let logLine: String?
    public let progress: Double?
    public let metadata: [String: String]?

    public init(
        stepID: PipelineStepID,
        summary: String,
        level: RunLogLevel = .info,
        category: String = "progress",
        logLine: String? = nil,
        progress: Double? = nil,
        metadata: [String: String]? = nil
    ) {
        self.stepID = stepID
        self.level = level
        self.category = category
        self.summary = summary
        self.logLine = logLine
        self.progress = progress
        self.metadata = metadata
    }
}

public typealias PipelineProgressHandler = @Sendable (PipelineProgressEvent) -> Void
