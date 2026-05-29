import Foundation

struct LLMRequestFailure: Error, Sendable {
    enum Category: String, Sendable {
        case configuration
        case network
        case timeout
        case rateLimited
        case httpClient
        case httpServer
        case emptyContent
        case truncatedOutput
        case invalidEnvelope
        case jsonParse
        case modelSchema
    }

    let category: Category
    let message: String
    let isRetryable: Bool
    let metadata: [String: String]
    let responsePreview: String?

    var logDetail: String {
        var parts = [message]
        if let preview = responsePreview, !preview.isEmpty {
            parts.append("responsePreview=\(preview.prefix(240))")
        }
        return parts.joined(separator: " | ")
    }
}

enum LLMRequestSupport {
    static let maxAttempts = 3
    private static let retryDelaySeconds: [UInt64] = [2, 5]

    static func retryDelayNanoseconds(beforeAttempt attempt: Int) -> UInt64 {
        guard attempt > 1 else { return 0 }
        let index = min(attempt - 2, retryDelaySeconds.count - 1)
        return retryDelaySeconds[index] * 1_000_000_000
    }

    static func wrap(_ error: Error, responsePreview: String? = nil) -> LLMRequestFailure {
        if let failure = error as? LLMRequestFailure {
            return failure
        }
        if let autoCut = error as? AutoCutError {
            return wrapAutoCutError(autoCut, responsePreview: responsePreview)
        }
        if let urlError = error as? URLError {
            return wrapURLError(urlError)
        }
        if let decoding = error as? DecodingError {
            return wrapDecodingError(decoding, responsePreview: responsePreview)
        }
        return LLMRequestFailure(
            category: .network,
            message: error.localizedDescription,
            isRetryable: true,
            metadata: ["underlyingError": String(reflecting: type(of: error))],
            responsePreview: responsePreview
        )
    }

    static func userFacingMessage(failure: LLMRequestFailure, attempts: Int) -> String {
        let attemptNote = attempts > 1 ? "（已自动重试 \(attempts) 次）" : ""
        switch failure.category {
        case .configuration:
            return "DeepSeek 配置错误\(attemptNote)：\(failure.message)"
        case .network:
            return "DeepSeek 网络异常\(attemptNote)：\(failure.message)"
        case .timeout:
            return "DeepSeek 请求超时\(attemptNote)：\(failure.message)"
        case .rateLimited:
            return "DeepSeek 请求过于频繁\(attemptNote)：\(failure.message)"
        case .httpClient:
            return "DeepSeek 请求被拒绝\(attemptNote)：\(failure.message)"
        case .httpServer:
            return "DeepSeek 服务端异常\(attemptNote)：\(failure.message)"
        case .emptyContent:
            return "DeepSeek 返回空内容\(attemptNote)：\(failure.message)"
        case .truncatedOutput:
            return "DeepSeek 输出被截断\(attemptNote)：\(failure.message)"
        case .invalidEnvelope:
            return "DeepSeek 响应格式异常\(attemptNote)：\(failure.message)"
        case .jsonParse, .modelSchema:
            return "DeepSeek 返回的 JSON 无法解析\(attemptNote)：\(failure.message)"
        }
    }

    static func pipelineFallbackReason(for error: Error) -> String {
        if let failure = error as? LLMRequestFailure {
            return "大模型编排失败，已改用 ASR 顺序回退。\(userFacingMessage(failure: failure, attempts: maxAttempts))"
        }
        if let autoCut = error as? AutoCutError, case .alignmentFailed(let msg) = autoCut {
            return "大模型编排失败，已改用 ASR 顺序回退。\(msg)"
        }
        return "大模型编排失败，已改用 ASR 顺序回退。\(error.localizedDescription)"
    }

    static func errorArtifactPayload(failure: LLMRequestFailure, attempts: Int) -> [String: Any] {
        var payload: [String: Any] = [
            "attempts": attempts,
            "category": failure.category.rawValue,
            "message": failure.message,
            "isRetryable": failure.isRetryable,
            "metadata": failure.metadata,
        ]
        if let preview = failure.responsePreview {
            payload["responsePreview"] = String(preview.prefix(4000))
        }
        return payload
    }

    private static func wrapAutoCutError(_ error: AutoCutError, responsePreview: String?) -> LLMRequestFailure {
        switch error {
        case .missingAPIKey:
            return LLMRequestFailure(
                category: .configuration,
                message: "请先在设置中配置 DeepSeek API Key",
                isRetryable: false,
                metadata: [:],
                responsePreview: responsePreview
            )
        case .invalidResponse:
            return LLMRequestFailure(
                category: .invalidEnvelope,
                message: "响应缺少 choices/message 结构",
                isRetryable: true,
                metadata: [:],
                responsePreview: responsePreview
            )
        case .alignmentFailed(let msg):
            let lower = msg.lowercased()
            if lower.contains("finish_reason=length") || lower.contains("被截断") {
                return LLMRequestFailure(
                    category: .truncatedOutput,
                    message: msg,
                    isRetryable: false,
                    metadata: [:],
                    responsePreview: responsePreview
                )
            }
            if lower.contains("空 content") {
                return LLMRequestFailure(
                    category: .emptyContent,
                    message: msg,
                    isRetryable: true,
                    metadata: [:],
                    responsePreview: responsePreview
                )
            }
            if lower.contains("无效的 api") || lower.contains("401") || lower.contains("403") {
                return LLMRequestFailure(
                    category: .httpClient,
                    message: msg,
                    isRetryable: false,
                    metadata: [:],
                    responsePreview: responsePreview
                )
            }
            return LLMRequestFailure(
                category: .httpServer,
                message: msg,
                isRetryable: true,
                metadata: [:],
                responsePreview: responsePreview
            )
        default:
            return LLMRequestFailure(
                category: .configuration,
                message: error.localizedDescription,
                isRetryable: false,
                metadata: [:],
                responsePreview: responsePreview
            )
        }
    }

    private static func wrapURLError(_ error: URLError) -> LLMRequestFailure {
        let message: String
        let category: LLMRequestFailure.Category
        let retryable: Bool

        switch error.code {
        case .timedOut:
            message = "请求超过 300 秒仍未完成"
            category = .timeout
            retryable = true
        case .networkConnectionLost:
            message = "网络连接中断，数据在传输途中丢失"
            category = .network
            retryable = true
        case .notConnectedToInternet:
            message = "当前无网络连接"
            category = .network
            retryable = true
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            message = "无法连接到 DeepSeek 服务器（\(error.code.rawValue)）"
            category = .network
            retryable = true
        case .cancelled:
            message = "请求已取消"
            category = .network
            retryable = false
        case .badURL, .unsupportedURL:
            message = "API 地址无效"
            category = .configuration
            retryable = false
        default:
            message = "\(error.localizedDescription)（URLError \(error.code.rawValue)）"
            category = .network
            retryable = true
        }

        return LLMRequestFailure(
            category: category,
            message: message,
            isRetryable: retryable,
            metadata: ["urlErrorCode": "\(error.code.rawValue)"],
            responsePreview: nil
        )
    }

    private static func wrapDecodingError(_ error: DecodingError, responsePreview: String?) -> LLMRequestFailure {
        let detail: String
        let category: LLMRequestFailure.Category
        switch error {
        case .keyNotFound(let key, _):
            detail = "缺少字段 \(key.stringValue)"
            category = .modelSchema
        case .typeMismatch(_, let context):
            detail = context.debugDescription
            category = .modelSchema
        case .valueNotFound(_, let context):
            detail = context.debugDescription
            category = .modelSchema
        case .dataCorrupted(let context):
            detail = context.debugDescription
            category = .jsonParse
        @unknown default:
            detail = error.localizedDescription
            category = .jsonParse
        }

        return LLMRequestFailure(
            category: category,
            message: detail,
            isRetryable: true,
            metadata: ["decodingError": String(reflecting: error)],
            responsePreview: responsePreview
        )
    }

    static func httpFailure(statusCode: Int, body: String) -> LLMRequestFailure {
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = trimmedBody.isEmpty ? nil : String(trimmedBody.prefix(500))
        let metadata = ["statusCode": "\(statusCode)"]

        switch statusCode {
        case 401:
            return LLMRequestFailure(
                category: .httpClient,
                message: "API Key 无效或未授权（HTTP 401）",
                isRetryable: false,
                metadata: metadata,
                responsePreview: preview
            )
        case 403:
            return LLMRequestFailure(
                category: .httpClient,
                message: "API Key 无权限访问该模型（HTTP 403）",
                isRetryable: false,
                metadata: metadata,
                responsePreview: preview
            )
        case 404:
            return LLMRequestFailure(
                category: .configuration,
                message: "API 地址或模型不存在（HTTP 404）",
                isRetryable: false,
                metadata: metadata,
                responsePreview: preview
            )
        case 408:
            return LLMRequestFailure(
                category: .timeout,
                message: "服务端等待超时（HTTP 408）",
                isRetryable: true,
                metadata: metadata,
                responsePreview: preview
            )
        case 429:
            return LLMRequestFailure(
                category: .rateLimited,
                message: "请求过于频繁，请稍后再试（HTTP 429）",
                isRetryable: true,
                metadata: metadata,
                responsePreview: preview
            )
        case 500...599:
            return LLMRequestFailure(
                category: .httpServer,
                message: "DeepSeek 服务端错误（HTTP \(statusCode)）",
                isRetryable: true,
                metadata: metadata,
                responsePreview: preview
            )
        default:
            return LLMRequestFailure(
                category: .httpClient,
                message: "API 请求失败（HTTP \(statusCode)）",
                isRetryable: statusCode >= 500,
                metadata: metadata,
                responsePreview: preview
            )
        }
    }
}
