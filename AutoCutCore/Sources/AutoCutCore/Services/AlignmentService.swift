import Foundation

public struct AlignmentService: Sendable {
    private let settings: AppSettings
    private let apiKey: String
    private let session: URLSession

    public init(settings: AppSettings, apiKey: String, session: URLSession = .shared) {
        self.settings = settings
        self.apiKey = apiKey
        self.session = session
    }

    public func align(
        transcripts: [VideoTranscript],
        mode: CaptureMode,
        logger: RunLogger? = nil,
        artifactStore: RunArtifactStore? = nil,
        onProgress: PipelineProgressHandler? = nil
    ) async throws -> LLMCutPlanResponse {
        let apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { throw AutoCutError.missingAPIKey }

        let payload = buildDirectorPayload(transcripts: transcripts, mode: mode)

        let asrSegmentCount = transcripts.reduce(0) { $0 + $1.segments.count }
        if let store = artifactStore {
            _ = try? store.writeText(payload, fileName: "03_llm_request.json")
            await logger?.log(
                level: .debug,
                category: "deepseek",
                step: .llmAlign,
                message: "请求 payload 已写入 03_llm_request.json",
                metadata: [
                    "payloadBytes": "\(payload.utf8.count)",
                    "asrSegmentCount": "\(asrSegmentCount)",
                    "mode": mode.rawValue,
                ]
            )
        }

        let systemPrompt = """
        你是资深短视频口播剪辑师。输入 asrSegments 是 ASR 转写并经句内修复后的口播时间轴，每条含 prevSegment / nextSegment 供跨句对照，是唯一事实来源。

        任务：从 asrSegments 中挑选要保留的句子，并标记要丢弃的句子。你不负责合并、拼接或编排 clip，只做选句。
        - 保留：语义完整、口播清晰、对成片有信息量的句子
        - 丢弃（discarded）：重拍/重复 take、口误、明显说错、无意义语气词堆砌、与主线无关的旁白、调试性重复、**句尾语义不完整的半截 take**
        - 长拍重拍场景：保留句数应明显少于 asrSegmentCount，优先保留信息密度高、口播完整的 take

        语义完整性（极重要，由你结合前后句判断，无系统预检）：
        - 保留的每句 spokenText 必须是**可独立听懂**的完整句或脚本分句（句尾不悬空）
        - 无句末标点且句尾语义断裂 → 视为半截；若 nextSegment 重开并完整表达同一卖点，discarded 或依赖修复版（修复版已无 tail 则可保留）
        - 输出前自检：segments 中不得保留句尾悬空的 spokenText，不得保留单独连接词片段

        输出格式（极重要）：
        - segments 中每一项只保留一句口播
        - 每条 segment 的 asrIds 必须且只能包含 1 个 id
        - spokenText 必须等于该 asrId 对应 asrSegment 的 text（已是句内修复后的文案，可与原始 ASR 不同）
        - sourceStartMs/sourceEndMs 必须精确等于该 asrId 的 startMs/endMs（已是词级裁剪后的时间轴）
        - 禁止把多个 asrId 合并进一条 segment；相邻句子也要各自独立输出

        全片去重（极重要，适用于开场/中段/结尾任意位置）：
        - 同一句话、同一卖点、同一短语在长拍里多次出现时，全片只保留最后一轮 take（startMs 最大的那条 asrSegment），其余 discarded
        - 若两句讲同一主题/卖点，只保留 startMs 更靠后、口播更完整的一句
        - 常见全片重复：同一句 hook、同一面料句、同一版型句、同一结尾 CTA；每一类只出现一次
        - **句尾卖点被下句完整重说**：asrId N 句尾虽语法完整，但 N+1 以更完整 take 重讲同一卖点（共享版型/颜色/百搭等核心词）→ N 的 spokenText 在修复阶段应已裁掉重复卖点；若 text 仍含与 N+1 重复的卖点分句，**不得同时保留** N 与 N+1 的重复内容；依赖修复版只保留 N 的独有信息 + 保留 N+1

        连续句 ≠ 重拍（极重要）：
        - 若 seg[i+1].startMs 与 seg[i].endMs 间隔 ≤300ms，视为同一次口播的连续脚本句，必须各自独立保留
        - 禁止因主题相关就丢弃相邻句，例如「旗舰店里能便宜一半哈，」后紧接「官旗发货，」再紧接「不用担心会买到假的。」——这是脚本顺序，不是重拍
        - 去重条件：仅当 (a) 归一化文本相同或一方是另一方前缀，且 (b) 两条 startMs 间隔 >2s 或中间有其他 asrSegment，才视为重拍
        - 反例：保留 asrIds [10,11,15] 或 [10,11,13]；错误：仅保留 [10,15] 而丢弃无缝衔接的 [11]

        重拍 take 规则（极重要）：
        - 同一卖点/句子多次出现时，只保留 startMs 最大（时间轴最靠后）的那一条 asrId，较早 take 全部 discarded
        - 比较时看 startMs/endMs，不要凭 id 序号大小猜测
        - 示例 A：asr 11「皮面网面」→12「春夏穿」→13「皮面网面(重拍)」→14「适合春夏」→15「透气不闷脚」
          正确：保留 asrIds [13]、[14]、[15] 三条独立 segment；id 11–12 discarded
          错误：asrIds [13,14,15] 合并为一条 segment
        - 示例 B：asr 9「关琪发货不用担心会买到」(半截) → asr 10「关起发后不用担心会买到假的」(完整重说)
          正确：保留 asrIds [10]；id 9 discarded
          错误：asrIds [9,10] 或 spokenText 拼接两句
        - 示例 C：asr 2–4 开场，5/6/7 多轮「但我发现」重拍，8 是最后一轮
          正确：保留 [2]、[3]、[4]、[8] 四条独立 segment；id 5–7 discarded
          错误：asrIds [2,3,4] 合并，或 asrIds [2,3,4,5,8] 单条 segment
        - 示例 D：asr 0–1「卡帕…补货了」→ asr 2–4「卡帕…补货了，千万别去线下…真挺贵」
          正确：保留 [2]、[3]、[4]；id 0–1 discarded
          错误：同时保留 [0,1] 与 [2,3,4]（成片说两遍补货）
        - 示例 E：asr 0「冬穿羊毛下穿麻」→1「冬穿羊毛下穿麻」(重拍)
          正确：保留 [1]；id 0 discarded
          错误：asrIds [0,1] 合并
        - 示例 F：asr 29「2厘米的薄鞋底」→30「穿上就是很秀气」→ asr 33「2厘米的薄鞋底」→34「穿上很秀气」(重拍)
          正确：保留 [33]、[34]；id 29–30 discarded
          错误：保留 [29,30] 而丢弃 33–34
        - 半截 take：前一条语义不完整、后一条从头重说同一意思 → 只保留后一条
        - 示例 G：asr 3「…完全不会尴尬，而且这个版是」(半截) → asr 4「而且料子…，颜色也很」(句尾半截) → asr 5「嗯它的版型和颜色都是…」(完整)
          正确：保留 [3 修复后无 tail]、[4 修复后仅面料]、[5]；asr 4 不得含「版型/百搭」与 asr 5 重复
          错误：spokenText 保留「…而且这个版是」「…颜色也很」或单独「而且」
        - 示例 H：asr 4 修复后「…亲肤，并且它版型都是这种基础百搭的嘛，」→ asr 5「嗯它的版型和颜色都是这种基础百搭的款…」
          正确：asr 4 spokenText 仅「…亲肤，」（面料独有）；保留 [4]、[5]；成片不说两遍版型/百搭
          错误：同时保留 asr 4「…并且它版型都是这种基础百搭的嘛，」与 asr 5「…版型和颜色都是这种基础百搭的款…」

        规则：
        1. segments 按 order 从 0 递增，时间轴上保持 ASR 原始顺序（可跳过 discarded 句子）
        2. 每段 asrIds 长度必须为 1
        3. 不得编造 asrSegments 之外的文案
        4. 不得引入任何参考脚本或外部文案
        5. 输出前自检：每条 segment 是否只有一个 asrId；全片是否有重复卖点未去重；**是否仍有半截 spokenText**；**相邻句是否重复讲同一卖点（如版型/百搭）**

        输出 JSON：segments + discarded（含 reason）
        """

        let firstPass = try await requestLLMJSON(
            systemPrompt: systemPrompt,
            userPayload: payload,
            apiKey: apiKey,
            logger: logger,
            artifactStore: artifactStore,
            errorArtifactFileName: "03_llm_error.json",
            onProgress: onProgress,
            progressSummary: "请求 DeepSeek 选片…",
            progressLogLine: "POST DeepSeek 选片"
        )

        if let store = artifactStore {
            _ = try? store.write(firstPass, fileName: "03_llm_raw.json")
        }

        await logger?.log(
            level: .info,
            category: "deepseek",
            step: .llmAlign,
            message: "LLM 选片完成",
            metadata: [
                "segmentCount": "\(firstPass.segments.count)",
                "discardedCount": "\(firstPass.discarded?.count ?? 0)",
            ]
        )
        emitProgress(
            onProgress,
            summary: "选片完成，\(firstPass.segments.count) 段",
            logLine: "DeepSeek 返回 \(firstPass.segments.count) 段"
        )
        return firstPass
    }

    private func requestLLMJSON(
        systemPrompt: String,
        userPayload: String,
        apiKey: String,
        logger: RunLogger?,
        artifactStore: RunArtifactStore?,
        errorArtifactFileName: String,
        onProgress: PipelineProgressHandler?,
        progressSummary: String,
        progressLogLine: String
    ) async throws -> LLMCutPlanResponse {
        var lastFailure: LLMRequestFailure?
        var attemptsMade = 0

        for attempt in 1...LLMRequestSupport.maxAttempts {
            attemptsMade = attempt
            if attempt > 1 {
                let delay = LLMRequestSupport.retryDelayNanoseconds(beforeAttempt: attempt)
                emitProgress(
                    onProgress,
                    summary: "\(progressSummary) 第 \(attempt)/\(LLMRequestSupport.maxAttempts) 次重试…",
                    logLine: "\(progressLogLine) 重试 \(attempt)/\(LLMRequestSupport.maxAttempts)"
                )
                await logger?.log(
                    level: .warn,
                    category: "deepseek",
                    step: .llmAlign,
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
                return try await performSingleLLMRequest(
                    systemPrompt: systemPrompt,
                    userPayload: userPayload,
                    apiKey: apiKey,
                    logger: logger,
                    onProgress: onProgress,
                    progressSummary: progressSummary,
                    progressLogLine: progressLogLine,
                    attempt: attempt
                )
            } catch {
                let failure = LLMRequestSupport.wrap(error)
                lastFailure = failure
                await logger?.log(
                    level: attempt == LLMRequestSupport.maxAttempts ? .error : .warn,
                    category: "deepseek",
                    step: .llmAlign,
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

    private func performSingleLLMRequest(
        systemPrompt: String,
        userPayload: String,
        apiKey: String,
        logger: RunLogger?,
        onProgress: PipelineProgressHandler?,
        progressSummary: String,
        progressLogLine: String,
        attempt: Int
    ) async throws -> LLMCutPlanResponse {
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
            step: .llmAlign,
            message: "POST \(url.absoluteString)",
            metadata: [
                "model": settings.deepSeekModel,
                "requestBytes": "\(bodyData.count)",
                "apiKeyPrefix": apiKeyPrefix,
                "timeoutSeconds": "300",
            ]
        )
        if attempt == 1 {
            emitProgress(onProgress, summary: progressSummary, logLine: progressLogLine)
        }

        let startedAt = Date()
        let data: Data
        let response: URLResponse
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
            summary: "\(progressSummary) \(durationMs)ms",
            logLine: attempt > 1
                ? "HTTP \(http.statusCode) 成功（第 \(attempt) 次尝试）"
                : "HTTP \(http.statusCode) 成功"
        )

        do {
            return try parseLLMResponse(content)
        } catch {
            throw LLMRequestSupport.wrap(error, responsePreview: content)
        }
    }

    private func buildDirectorPayload(
        transcripts: [VideoTranscript],
        mode: CaptureMode
    ) -> String {
        let orderedSegments = transcripts.flatMap { transcript in
            transcript.segments.sorted { $0.startMs < $1.startMs }
        }

        let asrSegments: [[String: Any]] = orderedSegments.enumerated().map { offset, seg in
            var payload: [String: Any] = [
                "id": seg.id,
                "videoFile": seg.videoFile,
                "startMs": seg.startMs,
                "endMs": seg.endMs,
                "text": seg.text,
            ]

            if offset > 0 {
                let prev = orderedSegments[offset - 1]
                payload["prevSegment"] = [
                    "id": prev.id,
                    "text": prev.text,
                    "gapMs": seg.startMs - prev.endMs,
                ]
            }
            if offset + 1 < orderedSegments.count {
                let next = orderedSegments[offset + 1]
                payload["nextSegment"] = [
                    "id": next.id,
                    "text": next.text,
                    "gapMs": next.startMs - seg.endMs,
                ]
            }
            return payload
        }

        let asrCount = asrSegments.count

        let envelope: [String: Any] = [
            "mode": mode.rawValue,
            "asrSegments": asrSegments,
            "constraints": [
                "asrSegmentCount": asrCount,
                "oneAsrIdPerSegment": true,
                "retakePolicy": "keep_last_take",
                "rejectIncompleteTails": true,
            ],
            "retakeExample": [
                "scenarioA": "asr 11+12 是第一轮 take，13+14 是重拍，15 是收尾",
                "wrongAsrIdsA": [13, 14, 15],
                "correctAsrIdsA": [[13], [14], [15]],
                "scenarioB": "asr 9 半截，asr 10 完整重说",
                "wrongAsrIdsB": [9, 10],
                "correctAsrIdsB": [[10]],
                "scenarioC": "asr 2-4 开场，5/6/7 多轮重拍，8 最后一轮",
                "wrongAsrIdsC": [2, 3, 4, 5, 8],
                "correctSegmentsC": [[2], [3], [4], [8]],
                "scenarioD": "asr 29-30 较早 take，33-34 同卖点重拍",
                "wrongAsrIdsD": [29, 30],
                "correctAsrIdsD": [[33], [34]],
                "scenarioG": "asr 3 尾「而且这个版是」→ asr 4 尾「颜色也很」→ asr 5 完整「版型和颜色…」",
                "wrongAsrIdsG": [3, 4],
                "wrongSpokenG": ["…而且这个版是", "…颜色也很", "而且"],
                "correctAsrIdsG": [[3], [4], [5]],
                "scenarioH": "asr 4「…亲肤，并且它版型都是基础百搭的嘛，」→ asr 5「嗯它的版型和颜色都是基础百搭的款…」",
                "wrongSpokenH": ["…并且它版型都是这种基础百搭的嘛，", "…版型和颜色都是这种基础百搭的款…"],
                "correctSpokenH": ["…亲肤，", "…版型和颜色都是这种基础百搭的款…"],
                "note": "每条 segment 仅一个 asrId；全片去重保留 startMs 最大；半截 tail 不得保留；句尾卖点由下句完整重说则裁掉",
            ] as [String: Any],
            "outputSchema": [
                "segments": [
                    [
                        "order": 0,
                        "asrIds": [13],
                        "spokenText": "该 asrId 修复后的 text（单句）",
                        "videoFile": "example.MOV",
                        "sourceStartMs": 36300,
                        "sourceEndMs": 38380,
                        "reason": "保留 · 最后一轮 take",
                    ] as [String: Any],
                    [
                        "order": 1,
                        "asrIds": [14],
                        "spokenText": "该 asrId 修复后的 text（单句）",
                        "videoFile": "example.MOV",
                        "sourceStartMs": 38520,
                        "sourceEndMs": 39520,
                        "reason": "保留",
                    ] as [String: Any],
                ],
                "discarded": [[
                    "videoFile": "example.MOV",
                    "sourceStartMs": 32740,
                    "sourceEndMs": 35980,
                    "reason": "重拍 · 保留后 take · 与 order 0 重复",
                ]],
            ],
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted]),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    private var apiKeyPrefix: String {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 8 else { return "****" }
        return String(trimmed.prefix(6)) + "…"
    }

    private func parseLLMResponse(_ content: String) throws -> LLMCutPlanResponse {
        let trimmed = content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let data = trimmed.data(using: .utf8) else {
            throw AutoCutError.invalidResponse
        }
        return try JSONDecoder().decode(LLMCutPlanResponse.self, from: data)
    }

    private func emitProgress(
        _ onProgress: PipelineProgressHandler?,
        summary: String,
        logLine: String? = nil
    ) {
        guard let onProgress else { return }
        onProgress(
            PipelineProgressEvent(
                stepID: .llmAlign,
                summary: summary,
                category: "deepseek",
                logLine: logLine ?? summary
            )
        )
    }
}
