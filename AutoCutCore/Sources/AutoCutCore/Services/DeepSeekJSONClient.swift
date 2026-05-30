import Foundation

struct DeepSeekJSONClient: Sendable {
    private let settings: AppSettings
    private let apiKey: String
    private let session: URLSession

    init(settings: AppSettings, apiKey: String, session: URLSession = .shared) {
        self.settings = settings
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
    }

    func request<T: Decodable>(
        systemPrompt: String,
        userPayload: String,
        step: PipelineStepID,
        logger: RunLogger?,
        artifactStore: RunArtifactStore?,
        errorArtifactFileName: String,
        onProgress: PipelineProgressHandler?,
        progressSummary: String,
        progressLogLine: String,
        decode: (String) throws -> T
    ) async throws -> T {
        guard !apiKey.isEmpty else { throw AutoCutError.missingAPIKey }

        var lastFailure: LLMRequestFailure?
        var attemptsMade = 0

        for attempt in 1...LLMRequestSupport.maxAttempts {
            attemptsMade = attempt
            if attempt > 1 {
                let delay = LLMRequestSupport.retryDelayNanoseconds(beforeAttempt: attempt)
                emitProgress(
                    onProgress,
                    step: step,
                    summary: "\(progressSummary) 第 \(attempt)/\(LLMRequestSupport.maxAttempts) 次重试…",
                    logLine: "\(progressLogLine) 重试 \(attempt)/\(LLMRequestSupport.maxAttempts)"
                )
                await logger?.log(
                    level: .warn,
                    category: "deepseek",
                    step: step,
                    message: "DeepSeek 请求失败，准备重试",
                    detail: lastFailure?.logDetail,
                    metadata: lastFailure?.metadata.merging([
                        "attempt": "\(attempt)",
                        "maxAttempts": "\(LLMRequestSupport.maxAttempts)",
                        "retryDelaySeconds": "\(delay / 1_000_000_000)",
                        "category": lastFailure?.category.rawValue ?? "unknown",
                    ]) { $1 }
                )
                try await Task.sleep(nanoseconds: delay)
            }

            do {
                return try await performSingleRequest(
                    systemPrompt: systemPrompt,
                    userPayload: userPayload,
                    step: step,
                    logger: logger,
                    onProgress: onProgress,
                    progressSummary: progressSummary,
                    progressLogLine: progressLogLine,
                    attempt: attempt,
                    decode: decode
                )
            } catch {
                let failure = LLMRequestSupport.wrap(error)
                lastFailure = failure
                await logger?.log(
                    level: attempt == LLMRequestSupport.maxAttempts ? .error : .warn,
                    category: "deepseek",
                    step: step,
                    message: "DeepSeek 请求失败（\(attempt)/\(LLMRequestSupport.maxAttempts)）",
                    detail: failure.logDetail,
                    metadata: failure.metadata.merging([
                        "attempt": "\(attempt)",
                        "category": failure.category.rawValue,
                        "isRetryable": failure.isRetryable ? "true" : "false",
                    ]) { $1 }
                )
                if !failure.isRetryable || attempt == LLMRequestSupport.maxAttempts {
                    break
                }
            }
        }

        guard let lastFailure else {
            throw AutoCutError.alignmentFailed("DeepSeek 请求失败")
        }

        if let store = artifactStore,
           let data = try? JSONSerialization.data(
               withJSONObject: LLMRequestSupport.errorArtifactPayload(failure: lastFailure, attempts: attemptsMade),
               options: [.prettyPrinted, .sortedKeys]
           ),
           let json = String(data: data, encoding: .utf8) {
            _ = try? store.writeText(json, fileName: errorArtifactFileName)
        }

        throw AutoCutError.alignmentFailed(
            LLMRequestSupport.userFacingMessage(failure: lastFailure, attempts: attemptsMade)
        )
    }

    private func performSingleRequest<T>(
        systemPrompt: String,
        userPayload: String,
        step: PipelineStepID,
        logger: RunLogger?,
        onProgress: PipelineProgressHandler?,
        progressSummary: String,
        progressLogLine: String,
        attempt: Int,
        decode: (String) throws -> T
    ) async throws -> T {
        guard let url = settings.deepSeekChatCompletionsURL() else {
            throw LLMRequestFailure(
                category: .configuration,
                message: "无效的 DeepSeek API 地址，请检查设置",
                isRetryable: false,
                metadata: [:],
                responsePreview: nil
            )
        }

        var requestBody: [String: Any] = [
            "model": settings.deepSeekModel,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPayload],
            ],
            "response_format": ["type": "json_object"],
            "temperature": 0.2,
            "max_tokens": 32768,
            "stream": false,
            "thinking": ["type": settings.deepSeekChatCompletionOptions(for: settings.deepSeekModel).thinkingType],
        ]

        if let effort = settings.deepSeekChatCompletionOptions(for: settings.deepSeekModel).reasoningEffort {
            requestBody["reasoning_effort"] = effort
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let bodyData = try JSONSerialization.data(withJSONObject: requestBody)
        request.httpBody = bodyData
        request.timeoutInterval = 300

        await logger?.log(
            level: .info,
            category: "deepseek",
            step: step,
            message: "POST \(url.absoluteString)",
            metadata: [
                "model": settings.deepSeekModel,
                "requestBytes": "\(bodyData.count)",
                "apiKeyPrefix": apiKeyPrefix,
                "timeoutSeconds": "300",
            ]
        )
        if attempt == 1 {
            emitProgress(onProgress, step: step, summary: progressSummary, logLine: progressLogLine)
        }

        let startedAt = Date()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LLMRequestSupport.wrap(error)
        }
        let durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)

        guard let http = response as? HTTPURLResponse else {
            throw LLMRequestFailure(
                category: .invalidEnvelope,
                message: "未收到有效的 HTTP 响应",
                isRetryable: true,
                metadata: ["durationMs": "\(durationMs)"],
                responsePreview: nil
            )
        }

        var responseMeta: [String: String] = [
            "statusCode": "\(http.statusCode)",
            "durationMs": "\(durationMs)",
            "responseBytes": "\(data.count)",
        ]

        var finishReason: String?
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = root["choices"] as? [[String: Any]],
           let first = choices.first,
           let reason = first["finish_reason"] as? String {
            finishReason = reason
            responseMeta["finish_reason"] = reason
        }

        let responseBody = String(data: data, encoding: .utf8) ?? ""

        guard (200..<300).contains(http.statusCode) else {
            throw LLMRequestSupport.httpFailure(statusCode: http.statusCode, body: responseBody)
        }

        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = root["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any]
        else {
            throw LLMRequestFailure(
                category: .invalidEnvelope,
                message: "响应缺少 choices/message 结构",
                isRetryable: true,
                metadata: responseMeta,
                responsePreview: responseBody
            )
        }

        let content = (message["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if content.isEmpty {
            throw LLMRequestFailure(
                category: .emptyContent,
                message: "模型返回的 message.content 为空",
                isRetryable: true,
                metadata: responseMeta,
                responsePreview: responseBody
            )
        }

        if finishReason == "length" {
            throw LLMRequestFailure(
                category: .truncatedOutput,
                message: "输出过长被截断（finish_reason=length），请减少 ASR 段数后重试",
                isRetryable: false,
                metadata: responseMeta,
                responsePreview: content
            )
        }

        emitProgress(
            onProgress,
            step: step,
            summary: "\(progressSummary) \(durationMs)ms",
            logLine: attempt > 1
                ? "HTTP \(http.statusCode) 成功（第 \(attempt) 次尝试）"
                : "HTTP \(http.statusCode) 成功"
        )

        do {
            return try decode(content)
        } catch {
            throw LLMRequestSupport.wrap(error, responsePreview: content)
        }
    }

    private var apiKeyPrefix: String {
        guard apiKey.count > 8 else { return "****" }
        return String(apiKey.prefix(6)) + "…"
    }

    private func emitProgress(
        _ onProgress: PipelineProgressHandler?,
        step: PipelineStepID,
        summary: String,
        logLine: String? = nil
    ) {
        guard let onProgress else { return }
        onProgress(
            PipelineProgressEvent(
                stepID: step,
                summary: summary,
                category: "deepseek",
                logLine: logLine ?? summary
            )
        )
    }
}
