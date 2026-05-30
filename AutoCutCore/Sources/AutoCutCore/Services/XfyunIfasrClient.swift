import Foundation

public struct XfyunCredentials: Sendable {
    public let appId: String
    public let secretKey: String
    public let accessKeyId: String
    public let accessKeySecret: String
    public let llmLanguage: String

    public init(
        appId: String,
        secretKey: String = "",
        accessKeyId: String = "",
        accessKeySecret: String = "",
        llmLanguage: String = "autodialect"
    ) {
        self.appId = appId
        self.secretKey = secretKey
        self.accessKeyId = accessKeyId
        self.accessKeySecret = accessKeySecret
        self.llmLanguage = llmLanguage
    }
}

public struct XfyunIfasrClient: Sendable {
    public static let standardBaseURL = "https://raasr.xfyun.cn"
    public static let llmBaseURL = "https://office-api-ist-dx.iflyaisol.com"

    private let credentials: XfyunCredentials
    private let session: URLSession
    private let pollInterval: TimeInterval
    private let pollTimeout: TimeInterval

    public init(
        credentials: XfyunCredentials,
        session: URLSession = .shared,
        pollInterval: TimeInterval = 3,
        pollTimeout: TimeInterval = 3600
    ) {
        self.credentials = credentials
        self.session = session
        self.pollInterval = pollInterval
        self.pollTimeout = pollTimeout
    }

    public static func credentialError(for engine: AsrEngine, credentials: XfyunCredentials) -> String? {
        let appId = credentials.appId.trimmingCharacters(in: .whitespacesAndNewlines)
        switch engine {
        case .paraformer:
            return nil
        case .ifasrStandard:
            if appId.isEmpty { return "请先在设置中填写讯飞 AppId" }
            if credentials.secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "请先在设置中填写讯飞 Secret Key"
            }
        case .ifasrLLM:
            if appId.isEmpty { return "请先在设置中填写讯飞 AppId" }
            if credentials.accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "请先在设置中填写 APIKey（accessKeyId）"
            }
            if credentials.accessKeySecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "请先在设置中填写 APISecret（accessKeySecret）"
            }
            if let hint = XfyunAuth.llmCredentialHint(
                appId: credentials.appId,
                accessKeyId: credentials.accessKeyId,
                accessKeySecret: credentials.accessKeySecret
            ) {
                return hint
            }
        }
        return nil
    }

    public func transcribe(
        audioURL: URL,
        language: String = "zh",
        engine: AsrEngine
    ) async throws -> AsrTranscribeResponse {
        if let error = Self.credentialError(for: engine, credentials: credentials) {
            throw AutoCutError.transcriptionFailed(error)
        }

        let audioData = try Data(contentsOf: audioURL)
        let fileSize = audioData.count
        let durationMs = try await AudioDurationReader.durationMs(at: audioURL)
        let fileName = audioURL.lastPathComponent

        switch engine {
        case .paraformer:
            throw AutoCutError.transcriptionFailed("Paraformer 应通过本地 sidecar 调用")
        case .ifasrStandard:
            return try await transcribeStandard(
                audioData: audioData,
                fileName: fileName,
                fileSize: fileSize,
                durationMs: durationMs,
                language: language
            )
        case .ifasrLLM:
            return try await transcribeLLM(
                audioData: audioData,
                fileName: fileName,
                fileSize: fileSize,
                durationMs: durationMs,
                language: language
            )
        }
    }

    private func transcribeStandard(
        audioData: Data,
        fileName: String,
        fileSize: Int,
        durationMs: Int,
        language: String
    ) async throws -> AsrTranscribeResponse {
        let appId = credentials.appId.trimmingCharacters(in: .whitespacesAndNewlines)
        let secretKey = credentials.secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let (ts, signa) = XfyunAuth.standardSigna(appId: appId, secretKey: secretKey)

        let query = XfyunAuth.buildQuery([
            "appId": appId,
            "ts": String(ts),
            "signa": signa,
            "fileName": fileName,
            "fileSize": String(fileSize),
            "duration": String(durationMs),
            "language": mapStandardLanguage(language),
        ])
        let uploadURL = URL(string: "\(Self.standardBaseURL)/v2/api/upload?\(query)")!
        let uploadPayload = try await postJSON(url: uploadURL, body: audioData, contentType: "application/octet-stream")
        try assertSuccess(uploadPayload, action: "upload")
        let orderId = try extractOrderId(from: uploadPayload)

        let content = try await pollResult { [self] in
            let (pollTs, pollSigna) = XfyunAuth.standardSigna(appId: appId, secretKey: secretKey)
            let pollQuery = XfyunAuth.buildQuery([
                "appId": appId,
                "ts": String(pollTs),
                "signa": pollSigna,
                "orderId": orderId,
            ])
            let url = URL(string: "\(Self.standardBaseURL)/v2/api/getResult?\(pollQuery)")!
            return try await postJSON(url: url, body: Data("{}".utf8), contentType: "application/json")
        }

        return try makeResponse(from: content, engine: .ifasrStandard)
    }

    private func transcribeLLM(
        audioData: Data,
        fileName: String,
        fileSize: Int,
        durationMs: Int,
        language: String
    ) async throws -> AsrTranscribeResponse {
        let appId = credentials.appId.trimmingCharacters(in: .whitespacesAndNewlines)
        let accessKeyId = credentials.accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let accessKeySecret = credentials.accessKeySecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let mappedLanguage = mapLLMLanguage(language)

        let uploadPayload = try await uploadLLMWithRetry(
            appId: appId,
            accessKeyId: accessKeyId,
            accessKeySecret: accessKeySecret,
            audioData: audioData,
            fileName: fileName,
            fileSize: fileSize,
            durationMs: durationMs,
            language: mappedLanguage
        )
        let orderId = try extractOrderId(from: uploadPayload)

        let content = try await pollResult { [self] in
            try await fetchLLMResult(
                appId: appId,
                accessKeyId: accessKeyId,
                accessKeySecret: accessKeySecret,
                orderId: orderId
            )
        }

        return try makeResponse(from: content, engine: .ifasrLLM)
    }

    private func uploadLLMWithRetry(
        appId: String,
        accessKeyId: String,
        accessKeySecret: String,
        audioData: Data,
        fileName: String,
        fileSize: Int,
        durationMs: Int,
        language: String
    ) async throws -> [String: Any] {
        var lastCode = ""
        var lastDesc = ""

        for attempt in 1...3 {
            let signatureRandom = randomSignatureToken()
            let uploadParams = [
                "appId": appId,
                "accessKeyId": accessKeyId,
                "dateTime": XfyunAuth.llmDateTimeString(),
                "signatureRandom": signatureRandom,
                "fileSize": String(fileSize),
                "fileName": fileName,
                "language": language,
                "duration": String(durationMs),
            ]
            let uploadSignature = XfyunAuth.llmSignature(
                accessKeySecret: accessKeySecret,
                queryParams: uploadParams
            )
            let uploadURL = try XfyunAuth.buildPostURL(
                baseURL: Self.llmBaseURL,
                path: "/v2/upload",
                queryParams: uploadParams
            )

            let uploadPayload = try await postJSON(
                url: uploadURL,
                body: audioData,
                contentType: "application/octet-stream",
                extraHeaders: ["signature": uploadSignature]
            )
            let code = stringValue(uploadPayload["code"]) ?? ""
            if code == "000000" {
                return uploadPayload
            }

            lastCode = code
            lastDesc = stringValue(uploadPayload["descInfo"]) ?? stringValue(uploadPayload["desc"]) ?? "unknown"

            guard attempt < 3, Self.isRetryableXfyunCode(code) else {
                try assertSuccess(uploadPayload, action: "upload")
                return uploadPayload
            }
            try await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
        }

        throw AutoCutError.transcriptionFailed("讯飞 upload 失败 (\(lastCode))：\(lastDesc)")
    }

    private func fetchLLMResult(
        appId: String,
        accessKeyId: String,
        accessKeySecret: String,
        orderId: String
    ) async throws -> [String: Any] {
        var lastPayload: [String: Any] = [:]

        for attempt in 1...3 {
            let signatureRandom = randomSignatureToken()
            let resultParams = [
                "appId": appId,
                "accessKeyId": accessKeyId,
                "dateTime": XfyunAuth.llmDateTimeString(),
                "signatureRandom": signatureRandom,
                "orderId": orderId,
                "resultType": "transfer",
            ]
            let resultSignature = XfyunAuth.llmSignature(
                accessKeySecret: accessKeySecret,
                queryParams: resultParams
            )
            let url = try XfyunAuth.buildPostURL(
                baseURL: Self.llmBaseURL,
                path: "/v2/getResult",
                queryParams: resultParams
            )

            let payload = try await postJSON(
                url: url,
                body: Data("{}".utf8),
                contentType: "application/json",
                extraHeaders: ["signature": resultSignature]
            )
            let code = stringValue(payload["code"]) ?? ""
            if code == "000000" {
                return payload
            }

            lastPayload = payload

            guard attempt < 3, Self.isRetryableXfyunCode(code) else {
                try assertSuccess(payload, action: "getResult")
                return payload
            }
            try await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
        }

        try assertSuccess(lastPayload, action: "getResult")
        return lastPayload
    }

    private static func isRetryableXfyunCode(_ code: String) -> Bool {
        ["000002", "100012"].contains(code)
    }

    private func pollResult(
        fetch: () async throws -> [String: Any]
    ) async throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(pollTimeout)
        var sleepSeconds = pollInterval

        while Date() < deadline {
            let payload = try await fetch()
            try assertSuccess(payload, action: "getResult")
            guard let content = payload["content"] as? [String: Any] else {
                throw AutoCutError.transcriptionFailed("讯飞 getResult 缺少 content")
            }

            let orderInfo = content["orderInfo"] as? [String: Any] ?? [:]
            let status = intValue(orderInfo["status"]) ?? -999
            if status == 4 {
                guard let orderResult = content["orderResult"] as? String,
                      !orderResult.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AutoCutError.transcriptionFailed("讯飞转写完成但 orderResult 为空")
                }
                return content
            }
            if status == -1 {
                let failType = orderInfo["failType"] ?? "?"
                throw AutoCutError.transcriptionFailed("讯飞转写失败 (failType=\(failType))")
            }

            if let estimateMs = intValue(content["taskEstimateTime"]), estimateMs > 0 {
                sleepSeconds = max(pollInterval, Double(estimateMs) / 1000 / 2)
            } else {
                sleepSeconds = pollInterval
            }
            try await Task.sleep(nanoseconds: UInt64(min(sleepSeconds, 30) * 1_000_000_000))
        }

        throw AutoCutError.transcriptionFailed("讯飞转写轮询超时")
    }

    private func makeResponse(from content: [String: Any], engine: AsrEngine) throws -> AsrTranscribeResponse {
        guard let orderResult = content["orderResult"] as? String else {
            throw AutoCutError.transcriptionFailed("讯飞转写结果缺少 orderResult")
        }
        let segments = try XfyunLatticeParser.buildSegments(from: orderResult)
        guard !segments.isEmpty else {
            throw AutoCutError.transcriptionFailed("讯飞转写未产生句子分段")
        }
        let fullText = segments.map(\.text).joined()
        return AsrTranscribeResponse(
            segments: segments,
            fullText: fullText,
            engine: engine.engineIdentifier,
            paraformerRaw: nil
        )
    }

    private func postJSON(
        url: URL,
        body: Data,
        contentType: String,
        extraHeaders: [String: String] = [:]
    ) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = pollTimeout
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AutoCutError.transcriptionFailed("讯飞服务无响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw AutoCutError.transcriptionFailed("讯飞 HTTP \(http.statusCode)：\(bodyText)")
        }

        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AutoCutError.invalidResponse
        }
        return payload
    }

    private func assertSuccess(_ payload: [String: Any], action: String) throws {
        let code = stringValue(payload["code"]) ?? ""
        guard code == "000000" else {
            let desc = stringValue(payload["descInfo"]) ?? stringValue(payload["desc"]) ?? "unknown"
            if code == "000002" {
                throw AutoCutError.transcriptionFailed(
                    """
                    讯飞 \(action) 失败 (000002)：accessKeyId 无效、未开通权限，或服务端临时拒绝。\
                    请在控制台「我的应用 → 该应用 → 录音文件转写大模型」确认已开通，并填写：\
                    AppId、APIKey（accessKeyId）、APISecret（accessKeySecret）。\
                    若凭证无误，请稍后重试（该错误码有时会在凭证正确时误报）。\
                    原始信息：\(desc)
                    """
                )
            }
            if code == "100020" {
                throw AutoCutError.transcriptionFailed(
                    """
                    讯飞 \(action) 失败 (100020)：当前账号不支持 language=\(credentials.llmLanguage)。\
                    请在设置中尝试切换 language，或确认控制台已开通对应语种能力。\
                    原始信息：\(desc)
                    """
                )
            }
            throw AutoCutError.transcriptionFailed("讯飞 \(action) 失败 (\(code))：\(desc)")
        }
    }

    private func extractOrderId(from payload: [String: Any]) throws -> String {
        if let content = payload["content"] as? [String: Any],
           let orderId = stringValue(content["orderId"]), !orderId.isEmpty {
            return orderId
        }
        if let orderId = stringValue(payload["orderId"]), !orderId.isEmpty {
            return orderId
        }
        throw AutoCutError.transcriptionFailed("讯飞 upload 响应缺少 orderId")
    }

    private func mapStandardLanguage(_ language: String) -> String {
        let normalized = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["zh", "cn", "zh-cn", "zh_cn"].contains(normalized) { return "cn" }
        if ["en", "en-us", "en_us"].contains(normalized) { return "en" }
        return normalized.isEmpty ? "cn" : normalized
    }

    private func mapLLMLanguage(_ language: String) -> String {
        let configured = credentials.llmLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty { return configured }
        let normalized = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["minor", "autominor"].contains(normalized) { return "autominor" }
        return "autodialect"
    }

    private func randomSignatureToken() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<16).map { _ in alphabet.randomElement()! })
    }

    private func stringValue(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? Int { return String(number) }
        if let number = value as? Double { return String(Int(number)) }
        return nil
    }

    private func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? Double { return Int(number) }
        if let string = value as? String { return Int(string) }
        return nil
    }
}
