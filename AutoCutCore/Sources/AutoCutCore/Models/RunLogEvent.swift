import Foundation

public enum RunLogLevel: String, Codable, Sendable {
    case debug
    case info
    case warn
    case error
}

public struct RunLogEvent: Codable, Sendable {
    public let timestamp: Date
    public let level: RunLogLevel
    public let category: String
    public let stepID: PipelineStepID?
    public let message: String
    public let detail: String?
    public let progress: Double?
    public let metadata: [String: String]?

    public init(
        timestamp: Date = Date(),
        level: RunLogLevel,
        category: String,
        stepID: PipelineStepID? = nil,
        message: String,
        detail: String? = nil,
        progress: Double? = nil,
        metadata: [String: String]? = nil
    ) {
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.stepID = stepID
        self.message = message
        self.detail = detail
        self.progress = progress
        self.metadata = metadata
    }

    public init(from progress: PipelineProgressEvent) {
        timestamp = Date()
        level = progress.level
        category = progress.category
        stepID = progress.stepID
        message = progress.summary
        detail = progress.logLine
        self.progress = progress.progress
        metadata = progress.metadata
    }
}

public struct RunContext: Codable, Sendable {
    public let draftName: String
    public let projectID: String
    public let deepSeekModel: String
    public let deepSeekBaseURL: String
    public let videoCount: Int
    public let videoFiles: [String]
    public let captureMode: CaptureMode

    public init(
        draftName: String,
        projectID: String,
        deepSeekModel: String,
        deepSeekBaseURL: String,
        videoCount: Int,
        videoFiles: [String],
        captureMode: CaptureMode
    ) {
        self.draftName = draftName
        self.projectID = projectID
        self.deepSeekModel = deepSeekModel
        self.deepSeekBaseURL = deepSeekBaseURL
        self.videoCount = videoCount
        self.videoFiles = videoFiles
        self.captureMode = captureMode
    }
}
