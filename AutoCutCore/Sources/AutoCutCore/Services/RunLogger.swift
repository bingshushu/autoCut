import Foundation

public actor RunLogger {
    public static let textLogFileName = "run.log"
    public static let jsonlLogFileName = "run_events.jsonl"

    public let runFolder: URL
    public let textLogURL: URL
    public let jsonlLogURL: URL

    private let textHandle: FileHandle
    private let jsonlHandle: FileHandle
    private let textFormatter: DateFormatter
    private let encoder: JSONEncoder

    public static var appLogURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let folder = appSupport.appendingPathComponent("autoCut/logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("app.log")
    }

    public init(runFolder: URL) throws {
        self.runFolder = runFolder
        textLogURL = runFolder.appendingPathComponent(Self.textLogFileName)
        jsonlLogURL = runFolder.appendingPathComponent(Self.jsonlLogFileName)

        if !FileManager.default.fileExists(atPath: textLogURL.path) {
            FileManager.default.createFile(atPath: textLogURL.path, contents: nil)
        }
        if !FileManager.default.fileExists(atPath: jsonlLogURL.path) {
            FileManager.default.createFile(atPath: jsonlLogURL.path, contents: nil)
        }

        textHandle = try FileHandle(forWritingTo: textLogURL)
        jsonlHandle = try FileHandle(forWritingTo: jsonlLogURL)
        textHandle.seekToEndOfFile()
        jsonlHandle.seekToEndOfFile()

        textFormatter = DateFormatter()
        textFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
    }

    public func logRunStart(context: RunContext) async {
        await log(
            level: .info,
            category: "run",
            step: nil,
            message: "开始生成 run",
            metadata: [
                "draftName": context.draftName,
                "projectID": context.projectID,
                "deepSeekModel": context.deepSeekModel,
                "deepSeekBaseURL": context.deepSeekBaseURL,
                "videoCount": "\(context.videoCount)",
                "captureMode": context.captureMode.rawValue,
            ]
        )
        for (index, file) in context.videoFiles.enumerated() {
            await log(
                level: .debug,
                category: "input",
                step: nil,
                message: "视频素材 \(index + 1)",
                metadata: ["path": file]
            )
        }
        if let data = try? encoder.encode(context) {
            try? data.write(to: runFolder.appendingPathComponent("00_run_context.json"))
        }
    }

    public func log(
        level: RunLogLevel,
        category: String,
        step: PipelineStepID? = nil,
        message: String,
        detail: String? = nil,
        progress: Double? = nil,
        metadata: [String: String]? = nil
    ) async {
        let event = RunLogEvent(
            level: level,
            category: category,
            stepID: step,
            message: message,
            detail: detail,
            progress: progress,
            metadata: metadata
        )
        await append(event)
    }

    public func logProgress(_ event: PipelineProgressEvent) async {
        await append(RunLogEvent(from: event))
    }

    public func logStepTransition(
        step: PipelineStepID,
        status: PipelineStepStatus,
        summary: String,
        detail: String? = nil,
        progress: Double? = nil
    ) async {
        let level: RunLogLevel = status == .failed ? .error : .info
        await log(
            level: level,
            category: "step",
            step: step,
            message: "[\(status.rawValue)] \(summary)",
            detail: detail,
            progress: progress,
            metadata: ["stepStatus": status.rawValue]
        )
    }

    public func logError(
        step: PipelineStepID?,
        category: String,
        message: String,
        error: Error,
        metadata: [String: String]? = nil
    ) async {
        var meta = metadata ?? [:]
        meta["errorType"] = String(reflecting: type(of: error))
        meta["errorDescription"] = error.localizedDescription
        await log(
            level: .error,
            category: category,
            step: step,
            message: message,
            detail: error.localizedDescription,
            metadata: meta
        )
    }

    private func append(_ event: RunLogEvent) async {
        let textLine = formatTextLine(event)
        if let data = (textLine + "\n").data(using: .utf8) {
            textHandle.write(data)
        }

        if let jsonData = try? encoder.encode(event), var line = String(data: jsonData, encoding: .utf8) {
            line += "\n"
            if let data = line.data(using: .utf8) {
                jsonlHandle.write(data)
            }
        }

        await Self.mirrorToAppLog(textLine)
    }

    private func formatTextLine(_ event: RunLogEvent) -> String {
        let ts = textFormatter.string(from: event.timestamp)
        let step = event.stepID.map { $0.rawValue } ?? "-"
        var line = "\(ts) [\(event.level.rawValue.uppercased())] [\(step)/\(event.category)] \(event.message)"
        if let detail = event.detail, !detail.isEmpty {
            line += " | \(detail)"
        }
        if let progress = event.progress {
            line += " | progress=\(String(format: "%.4f", progress))"
        }
        if let metadata = event.metadata, !metadata.isEmpty {
            let meta = metadata.keys.sorted().map { "\($0)=\(metadata[$0] ?? "")" }.joined(separator: " ")
            line += " | \(meta)"
        }
        return line
    }

    private static func mirrorToAppLog(_ line: String) async {
        let url = appLogURL
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        handle.seekToEndOfFile()
        if let data = (line + "\n").data(using: .utf8) {
            handle.write(data)
        }
        try? handle.close()
    }
}
