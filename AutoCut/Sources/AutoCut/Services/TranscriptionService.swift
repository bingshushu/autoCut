import AutoCutCore
import AVFoundation
import Foundation

actor TranscriptionService {
    private var appSettings: AppSettings
    private var xfyunSecretKey: String = ""
    private var xfyunAccessKeySecret: String = ""
    private let asrCache: AsrResultCache

    init(appSettings: AppSettings = AppSettings(), asrCache: AsrResultCache = AsrResultCache()) {
        self.appSettings = appSettings
        self.asrCache = asrCache
    }

    func updateConfiguration(
        appSettings: AppSettings,
        xfyunSecretKey: String = "",
        xfyunAccessKeySecret: String = ""
    ) {
        self.appSettings = appSettings
        self.xfyunSecretKey = xfyunSecretKey
        self.xfyunAccessKeySecret = xfyunAccessKeySecret
    }

    func prewarm(onProgress: PipelineProgressHandler? = nil) async throws {
        switch appSettings.asrEngine {
        case .paraformer:
            let client = try makeClient(baseURLString: appSettings.paraformerServiceURL)
            let health = try await client.health()
            guard health.ready else {
                throw AutoCutError.transcriptionFailed(
                    "Paraformer 服务未就绪（\(health.status)）。请先运行 ./scripts/services.sh"
                )
            }
            onProgress?(PipelineProgressEvent(
                stepID: .transcribe,
                summary: "Paraformer 服务已连接",
                category: "asr",
                logLine: "\(appSettings.paraformerServiceURL) · \(health.model)",
                progress: 1
            ))
        case .ifasrStandard, .ifasrLLM:
            let credentials = appSettings.xfyunCredentials(
                secretKey: xfyunSecretKey,
                accessKeySecret: xfyunAccessKeySecret
            )
            if let error = XfyunIfasrClient.credentialError(for: appSettings.asrEngine, credentials: credentials) {
                throw AutoCutError.transcriptionFailed(error)
            }
            onProgress?(PipelineProgressEvent(
                stepID: .transcribe,
                summary: "讯飞 ASR 已配置",
                category: "asr",
                logLine: appSettings.asrEngine.displayName,
                progress: 1
            ))
        }
    }

    func transcribe(
        videoURL: URL,
        videoFileName: String,
        videoIndex: Int,
        videoCount: Int,
        onProgress: PipelineProgressHandler? = nil
    ) async throws -> TranscribeVideoResult {
        let emit: PipelineProgressHandler = { event in onProgress?(event) }

        emit(PipelineProgressEvent(
            stepID: .transcribe,
            summary: "提取音频 \(videoIndex)/\(videoCount)：\(videoFileName)",
            category: "audio",
            logLine: "从视频导出 M4A 音轨",
            progress: Double(videoIndex - 1) / Double(max(videoCount, 1)),
            metadata: ["videoFile": videoFileName, "videoIndex": "\(videoIndex)"]
        ))

        let audioURL = try await AudioExtractor.extractAudio(from: videoURL) { fraction in
            emit(PipelineProgressEvent(
                stepID: .transcribe,
                summary: "提取音频 \(videoIndex)/\(videoCount) \(Int(fraction * 100))%",
                logLine: videoFileName,
                progress: (Double(videoIndex - 1) + fraction * 0.15) / Double(max(videoCount, 1))
            ))
        }
        defer { try? FileManager.default.removeItem(at: audioURL) }

        let request = AsrTranscribeRequest(
            audioPath: audioURL.path,
            videoFile: videoFileName,
            language: "zh"
        )

        emit(PipelineProgressEvent(
            stepID: .transcribe,
            summary: "转写 \(videoIndex)/\(videoCount)：\(videoFileName)",
            category: "asr",
            logLine: appSettings.asrEngine.displayName,
            progress: (Double(videoIndex - 1) + 0.2) / Double(max(videoCount, 1))
        ))

        let cacheHit = asrCache.load(videoFile: videoFileName, engine: appSettings.asrEngine) != nil
        if cacheHit {
            emit(PipelineProgressEvent(
                stepID: .transcribe,
                summary: "命中 ASR 缓存 \(videoIndex)/\(videoCount)：\(videoFileName)",
                category: "asr",
                logLine: "命中 ASR 缓存",
                progress: (Double(videoIndex - 1) + 0.35) / Double(max(videoCount, 1))
            ))
        }

        let response = try await transcribeAudio(
            request,
            audioURL: audioURL,
            videoFileName: videoFileName
        )
        let engineUsed = response.engine ?? appSettings.asrEngine.engineIdentifier

        let rawTranscript = makeTranscript(
            from: response,
            videoFileName: videoFileName,
            videoPath: videoURL.path,
            startingSegmentID: 0
        )
        let mergedTranscript = AsrSentenceMerger.merge(rawTranscript, startingSegmentID: 0)
        let paraformerRaw = response.paraformerRaw

        guard !rawTranscript.segments.isEmpty else {
            throw AutoCutError.transcriptionFailed("转写结果为空：\(videoFileName)")
        }

        emit(PipelineProgressEvent(
            stepID: .transcribe,
            summary: "完成 \(videoIndex)/\(videoCount)：\(rawTranscript.segments.count) 段 ASR（\(engineUsed)）",
            logLine: videoFileName,
            progress: (Double(videoIndex - 1) + 0.85) / Double(max(videoCount, 1))
        ))

        let alignmentService = TimestampAlignmentService(settings: appSettings)
        let shouldAlign = await alignmentService.shouldAlign()
        guard shouldAlign else {
            return TranscribeVideoResult(
                raw: rawTranscript,
                final: mergedTranscript,
                alignmentApplied: false,
                asrEngineUsed: engineUsed,
                paraformerRaw: paraformerRaw
            )
        }

        emit(PipelineProgressEvent(
            stepID: .refineTimestamps,
            summary: "时间戳对齐 \(videoIndex)/\(videoCount)",
            category: "align",
            logLine: "FunASR fa-zh",
            progress: Double(videoIndex) / Double(max(videoCount, 1))
        ))
        do {
            let aligned = try await alignmentService.align(
                transcript: mergedTranscript,
                audioPath: audioURL.path
            )
            return TranscribeVideoResult(
                raw: rawTranscript,
                final: aligned,
                alignmentApplied: true,
                asrEngineUsed: engineUsed,
                paraformerRaw: paraformerRaw
            )
        } catch {
            if appSettings.forcedAlignMode == .remote {
                throw error
            }
            return TranscribeVideoResult(
                raw: rawTranscript,
                final: mergedTranscript,
                alignmentApplied: false,
                asrEngineUsed: engineUsed,
                paraformerRaw: paraformerRaw
            )
        }
    }

    func transcribeAll(
        videos: [VideoInput],
        onProgress: PipelineProgressHandler? = nil
    ) async throws -> TranscribeAllResult {
        let sorted = videos.sorted { $0.sortOrder < $1.sortOrder }

        var transcripts: [VideoTranscript] = []
        var rawTranscripts: [VideoTranscript] = []
        var asrEnginesUsed: [String] = []
        var paraformerRawDumps: [ParaformerRawVideoDump] = []
        var nextSegmentID = 0
        var alignmentApplied = false

        for (index, video) in sorted.enumerated() {
            let result = try await transcribe(
                videoURL: video.url,
                videoFileName: video.fileName,
                videoIndex: index + 1,
                videoCount: sorted.count,
                onProgress: onProgress
            )

            let startID = nextSegmentID
            let raw = reindex(transcript: result.raw, startingID: startID)
            let final = reindex(transcript: result.final, startingID: startID)
            nextSegmentID = startID + raw.segments.count

            rawTranscripts.append(raw)
            transcripts.append(final)
            asrEnginesUsed.append(result.asrEngineUsed)
            if let dump = result.paraformerRaw {
                paraformerRawDumps.append(dump)
            }
            alignmentApplied = alignmentApplied || result.alignmentApplied
        }

        return TranscribeAllResult(
            transcripts: transcripts,
            rawTranscripts: rawTranscripts,
            asrEnginesUsed: asrEnginesUsed,
            paraformerRawDumps: paraformerRawDumps,
            alignmentApplied: alignmentApplied
        )
    }

    private func transcribeAudio(
        _ request: AsrTranscribeRequest,
        audioURL: URL,
        videoFileName: String
    ) async throws -> AsrTranscribeResponse {
        if let cached = asrCache.load(videoFile: videoFileName, engine: appSettings.asrEngine) {
            return cached
        }

        let response: AsrTranscribeResponse
        switch appSettings.asrEngine {
        case .paraformer:
            response = try await transcribeParaformer(request)
        case .ifasrStandard, .ifasrLLM:
            let credentials = appSettings.xfyunCredentials(
                secretKey: xfyunSecretKey,
                accessKeySecret: xfyunAccessKeySecret
            )
            let client = XfyunIfasrClient(credentials: credentials)
            response = try await client.transcribe(
                audioURL: audioURL,
                language: request.language ?? "zh",
                engine: appSettings.asrEngine
            )
        }

        try? asrCache.save(videoFile: videoFileName, engine: appSettings.asrEngine, response: response)
        return response
    }

    private func transcribeParaformer(_ request: AsrTranscribeRequest) async throws -> AsrTranscribeResponse {
        let client = try makeClient(baseURLString: appSettings.paraformerServiceURL)
        return try await client.transcribe(request)
    }

    private func makeTranscript(
        from response: AsrTranscribeResponse,
        videoFileName: String,
        videoPath: String,
        startingSegmentID: Int
    ) -> VideoTranscript {
        var segments: [TranscriptSegment] = []
        var nextID = startingSegmentID
        for segment in response.segments {
            segments.append(
                TranscriptSegment(
                    id: nextID,
                    text: segment.text,
                    startMs: segment.startMs,
                    endMs: segment.endMs,
                    videoFile: videoFileName,
                    words: segment.words ?? []
                )
            )
            nextID += 1
        }
        return VideoTranscript(
            videoFile: videoFileName,
            videoPath: videoPath,
            segments: segments
        )
    }

    private func reindex(transcript: VideoTranscript, startingID: Int) -> VideoTranscript {
        var nextID = startingID
        let segments = transcript.segments.map { segment in
            let updated = TranscriptSegment(
                id: nextID,
                text: segment.text,
                startMs: segment.startMs,
                endMs: segment.endMs,
                videoFile: segment.videoFile,
                words: segment.words
            )
            nextID += 1
            return updated
        }
        return VideoTranscript(
            videoFile: transcript.videoFile,
            videoPath: transcript.videoPath,
            segments: segments
        )
    }

    private func makeClient(baseURLString: String) throws -> AsrServiceClient {
        try AsrServiceClient(baseURLString: baseURLString)
    }
}
