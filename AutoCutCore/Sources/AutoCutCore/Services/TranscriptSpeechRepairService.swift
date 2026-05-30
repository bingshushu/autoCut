import Foundation

public struct TranscriptSpeechRepairService: Sendable {
    private let settings: AppSettings
    private let apiKey: String
    private let client: DeepSeekJSONClient

    public init(settings: AppSettings, apiKey: String, session: URLSession = .shared) {
        self.settings = settings
        self.apiKey = apiKey
        self.client = DeepSeekJSONClient(settings: settings, apiKey: apiKey, session: session)
    }

    public func repair(
        transcripts: [VideoTranscript],
        logger: RunLogger? = nil,
        artifactStore: RunArtifactStore? = nil,
        onProgress: PipelineProgressHandler? = nil
    ) async throws -> LLMTranscriptRepairResponse {
        let payload = buildRepairPayload(transcripts: transcripts)
        let segmentCount = transcripts.reduce(0) { $0 + $1.segments.count }

        if let store = artifactStore {
            _ = try? store.writeText(payload, fileName: "02b_llm_repair_request.json")
            await logger?.log(
                level: .debug,
                category: "deepseek",
                step: .llmAlign,
                message: "句内修复请求 payload 已写入 02b_llm_repair_request.json",
                metadata: [
                    "payloadBytes": "\(payload.utf8.count)",
                    "segmentCount": "\(segmentCount)",
                ]
            )
        }

        let systemPrompt = """
        你是短视频口播字幕修复专家。输入 asrSegments 是 ASR 转写的单句口播，每条含 words 词级时间轴，以及 prevSegment / nextSegment 供**跨句**对照。

        任务：对每条 asrSegment 做**句内修复**，并结合前后句做**边界去重**，不选片、不合并 asrId、不丢弃整句 take（除非整句无法救）。
        - 识别并移除：口吃、短语重复、明显说错/重复的字词
        - 修正：同音错字（仅当 ASR 词中已有线索，不得编造新事实）
        - 半截/口误：若句尾语义断裂且无可靠补全，设 discard=true

        跨句边界去重（务必结合 prevSegment / nextSegment）：
        - 若本句句尾与下一句句首重复（接话、重说、半句被 ASR 拆成两句），去掉**本句**末尾重复词，由下一句保留完整表述
        - 若本句句首与上一句句尾重复，应修**上一句**去掉其句尾重复（本句保留句首完整内容）
        - 短语重复口吃仍遵循：同一句内保留后一次、去掉前一次

        输出 keepWordIndices：
        - 必须是 words 数组的下标（0-based），严格递增
        - 只列出应保留的词；口吃/重复/跨句边界重复对应的下标不要列入
        - 句内删词会在时间轴上拆成多段 clip；被移除词的音频不会出现在成片中

        cleanedText：
        - 由保留词语义连贯拼接/微调标点
        - 不得添加 ASR 未出现的商品名、数字、承诺
        - 可与 keepWordIndices 对应词略有标点差异

        示例 1（句内口吃，保留后一次）：
        text="刷到刷到如果还能拍的话，抓紧去多薅几单。"
        words 下标 0刷 1到 2刷 3到 4如果…
        第一次「刷到」(0,1) 为口吃，保留第二次 (2,3)
        keepWordIndices=[2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17]
        cleanedText="刷到如果还能拍的话，抓紧去多薅几单。"
        issues=["stutter:刷到刷到"]

        示例 2（句内口吃 + 句尾半截）：
        text="家里宝宝还没有戒尿不湿的，你们赶紧拿你们赶紧拿全家人的手机多薅几单，这是专"
        第一次 (8,9,10) 为口吃，保留第二次 (11,12,13)；句尾「这是专」去掉
        keepWordIndices=[0,1,2,3,4,5,6,7,11,12,13,14,15,16,17,18,19,20,21]
        cleanedText="家里宝宝还没有戒尿不湿的，你们赶紧拿全家人的手机多薅几单，"
        issues=["stutter:你们赶紧拿", "incomplete:这是专"]

        示例 3（跨句边界，修上一句去句尾）：
        prev="…而且大品牌的活动不常有哈，刷到如果"  next="刷到如果还能拍的话，抓紧去多薅几单"
        上一句 repair：去掉句尾「刷到如果」对应下标；下一句可不改或仅做句内修复
        issues=["cross_boundary:刷到如果"]

        示例 4（跨句边界，修上一句去句尾）：
        prev="…baby care夏日超薄空气纸尿裤，家里宝宝还没有"  next="家里宝宝还没有戒尿不湿的"
        上一句 repair：去掉句尾「家里宝宝还没有」；下一句保留完整句首
        issues=["cross_boundary:家里宝宝还没有"]

        规则：
        1. repairs 数组须覆盖所有需要改动的 asrId；无问题的句子可不输出
        2. discard=true 时 keepWordIndices 可为空数组
        3. 只输出 JSON：{ "repairs": [ { "asrId", "cleanedText", "keepWordIndices", "issues", "discard" } ] }
        """

        let response = try await client.request(
            systemPrompt: systemPrompt,
            userPayload: payload,
            step: .llmAlign,
            logger: logger,
            artifactStore: artifactStore,
            errorArtifactFileName: "02b_llm_repair_error.json",
            onProgress: onProgress,
            progressSummary: "请求 DeepSeek 句内修复…",
            progressLogLine: "POST DeepSeek 句内修复",
            decode: parseRepairResponse
        )

        if let store = artifactStore {
            _ = try? store.write(response, fileName: "02b_llm_repair.json")
        }

        await logger?.log(
            level: .info,
            category: "deepseek",
            step: .llmAlign,
            message: "句内修复完成",
            metadata: [
                "repairCount": "\(response.repairs.count)",
                "discardCount": "\(response.repairs.filter { $0.discard == true }.count)",
            ]
        )

        onProgress?(
            PipelineProgressEvent(
                stepID: .llmAlign,
                summary: "句内修复完成，\(response.repairs.count) 条改动",
                category: "deepseek",
                logLine: "DeepSeek 返回 \(response.repairs.count) 条 repair"
            )
        )

        return response
    }

    private func buildRepairPayload(transcripts: [VideoTranscript]) -> String {
        let asrSegments = transcripts.flatMap { transcript in
            let ordered = transcript.segments.sorted { $0.startMs < $1.startMs }
            return ordered.enumerated().map { offset, segment in
                let words = (segment.words.isEmpty
                    ? [TranscriptWord(text: segment.text, startMs: segment.startMs, endMs: segment.endMs)]
                    : segment.words
                ).enumerated().map { index, word in
                    [
                        "index": index,
                        "text": word.text,
                        "startMs": word.startMs,
                        "endMs": word.endMs,
                    ] as [String: Any]
                }

                var payload: [String: Any] = [
                    "id": segment.id,
                    "videoFile": segment.videoFile,
                    "startMs": segment.startMs,
                    "endMs": segment.endMs,
                    "text": segment.text,
                    "words": words,
                ]

                if offset > 0 {
                    let prev = ordered[offset - 1]
                    payload["prevSegment"] = [
                        "id": prev.id,
                        "text": prev.text,
                    ]
                }
                if offset + 1 < ordered.count {
                    let next = ordered[offset + 1]
                    payload["nextSegment"] = [
                        "id": next.id,
                        "text": next.text,
                    ]
                }

                return payload
            }
        }

        let envelope: [String: Any] = [
            "asrSegments": asrSegments,
            "outputSchema": [
                "repairs": [[
                    "asrId": 30,
                    "cleanedText": "刷到如果还能拍的话，抓紧去多薅几单。",
                    "keepWordIndices": [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17],
                    "issues": ["stutter:刷到刷到"],
                    "discard": false,
                ]],
            ],
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted]),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    private func parseRepairResponse(_ content: String) throws -> LLMTranscriptRepairResponse {
        let trimmed = content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let data = trimmed.data(using: .utf8) else {
            throw AutoCutError.invalidResponse
        }
        return try JSONDecoder().decode(LLMTranscriptRepairResponse.self, from: data)
    }
}
