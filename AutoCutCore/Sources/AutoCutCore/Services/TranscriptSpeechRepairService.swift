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
        let boundaryHints = TranscriptBoundaryDeduper.detectBoundaryHints(in: transcripts)
        let segmentCount = transcripts.reduce(0) { $0 + $1.segments.count }
        let payload = buildRepairPayload(transcripts: transcripts, boundaryHints: boundaryHints)

        if let store = artifactStore {
            _ = try? store.writeText(payload, fileName: "02b_llm_repair_request.json")
            if !boundaryHints.isEmpty {
                _ = try? store.write(boundaryHints, fileName: "02b_boundary_hints.json")
            }
            await logger?.log(
                level: .debug,
                category: "deepseek",
                step: .llmAlign,
                message: "句内修复请求 payload 已写入 02b_llm_repair_request.json",
                metadata: [
                    "payloadBytes": "\(payload.utf8.count)",
                    "segmentCount": "\(segmentCount)",
                    "boundaryHintCount": "\(boundaryHints.count)",
                ]
            )
        }

        var response = try await client.request(
            systemPrompt: Self.mainSystemPrompt,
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

        let remainingHints = remainingBoundaryHints(
            afterApplying: response,
            to: transcripts
        )
        if !remainingHints.isEmpty {
            await logger?.log(
                level: .warn,
                category: "deepseek",
                step: .llmAlign,
                message: "句内修复后仍有跨句边界重复，发起补修",
                metadata: [
                    "missCount": "\(remainingHints.count)",
                    "prevAsrIds": remainingHints.map { "\($0.prevAsrId)" }.joined(separator: ","),
                ]
            )

            onProgress?(
                PipelineProgressEvent(
                    stepID: .llmAlign,
                    summary: "跨句边界补修 \(remainingHints.count) 处…",
                    category: "deepseek",
                    logLine: "POST DeepSeek 跨句边界补修"
                )
            )

            let retryPayload = buildBoundaryRetryPayload(
                transcripts: transcripts,
                misses: remainingHints,
                priorRepairs: response
            )
            if let store = artifactStore {
                _ = try? store.writeText(retryPayload, fileName: "02b_llm_repair_boundary_request.json")
            }

            let retryResponse = try await client.request(
                systemPrompt: Self.boundaryRetrySystemPrompt,
                userPayload: retryPayload,
                step: .llmAlign,
                logger: logger,
                artifactStore: artifactStore,
                errorArtifactFileName: "02b_llm_repair_boundary_error.json",
                onProgress: onProgress,
                progressSummary: "请求 DeepSeek 跨句边界补修…",
                progressLogLine: "POST DeepSeek 跨句边界补修",
                decode: parseRepairResponse
            )

            if let store = artifactStore {
                _ = try? store.write(retryResponse, fileName: "02b_llm_repair_boundary.json")
            }

            response = mergeRepairs(base: response, additional: retryResponse)

            if let store = artifactStore {
                _ = try? store.write(response, fileName: "02b_llm_repair_merged.json")
            }

            let stillRemaining = remainingBoundaryHints(afterApplying: response, to: transcripts)
            if !stillRemaining.isEmpty {
                await logger?.log(
                    level: .warn,
                    category: "deepseek",
                    step: .llmAlign,
                    message: "跨句边界补修后仍有重复",
                    metadata: [
                        "missCount": "\(stillRemaining.count)",
                        "overlapTexts": stillRemaining.map(\.overlapText).joined(separator: "|"),
                    ]
                )
            }
        }

        await logger?.log(
            level: .info,
            category: "deepseek",
            step: .llmAlign,
            message: "句内修复完成",
            metadata: [
                "repairCount": "\(response.repairs.count)",
                "discardCount": "\(response.repairs.filter { $0.discard == true }.count)",
                "boundaryHintCount": "\(boundaryHints.count)",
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

    private static let mainSystemPrompt = """
    你是短视频口播字幕修复专家。输入 asrSegments 是 ASR 转写的单句口播，每条含 words 词级时间轴，以及 prevSegment / nextSegment 供**跨句**对照。boundaryHints 是系统预检出的跨句重复，**必须全部处理**。

    任务：对每条 asrSegment 做**句内修复**，并结合前后句做**边界去重**，不选片、不合并 asrId、不丢弃整句 take（除非整句无法救）。
    - 识别并移除：口吃、短语重复、明显说错/重复的字词
    - 修正：同音错字（仅当 ASR 词中已有线索，不得编造新事实）
    - 半截/口误：结合 prevSegment / nextSegment 判断；句尾语义断裂时 keepWordIndices 裁掉不完整部分；整句只剩语气词或无法救则 discard=true

    boundaryHints（若有）：
    - 每条 hint 指明 prevAsrId 句尾与 nextAsrId 句首重复 overlapText
    - **必须**为 prevAsrId 输出 repair：keepWordIndices 去掉句尾重复词（含 ASR 独立标点 token，如「，」）
    - nextAsrId 保留完整句首，通常无需改动
    - issues 必须含 cross_boundary:<overlapText>
    - 即使该句无口吃/句内问题，只要出现在 boundaryHints 里就必须输出 repair

    跨句边界与半截句（务必结合 prevSegment / nextSegment / boundaryHints）：
    - 若本句句尾与下一句句首重复（接话、重说、半句被 ASR 拆成两句），去掉**本句**末尾重复词，由下一句保留完整表述
    - 若本句句首与上一句句尾重复，应修**上一句**去掉其句尾重复（本句保留句首完整内容）
    - 若本句无句末标点且句尾语义悬空，而下一句重开完整表述同一卖点 → 裁掉本句句尾不完整部分
    - **句尾卖点被下句完整重说**（极重要）：本句末尾虽语法完整（如以「嘛，」结尾），但 nextSegment 以更完整 take 重讲同一卖点（共享核心词如版型/颜色/百搭/面料等）→ 裁掉本句末尾该卖点分句，只保留下一句；本句保留其**独有**信息（如面料、功能），issues 含 superseded:<被裁卖点>
    - 短语重复口吃仍遵循：同一句内保留后一次、去掉前一次
    - 句内口吃修完后，若句首只剩孤立连接词且是重开 take 残留，**一并去掉**（keepWordIndices 不含其下标），避免成片出现单独连接词

    输出 keepWordIndices：
    - 必须是 words 数组的下标（0-based），严格递增
    - 只列出应保留的词；口吃/重复/跨句边界重复/半截句尾对应的下标不要列入
    - 句内删词会在时间轴上拆成多段 clip；被移除词的音频不会出现在成片中
    - **禁止**因删口吃词而留下仅含连接词的孤立 clipRun

    cleanedText：
    - 由保留词语义连贯拼接/微调标点
    - 不得添加 ASR 未出现的商品名、数字、承诺
    - 可与 keepWordIndices 对应词略有标点差异
    - 输出前自检：cleanedText 句尾须语义完整，不得悬空；若 nextSegment 已完整重说本句末尾卖点，cleanedText 不得仍含该重复卖点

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

    示例 4（跨句边界 + 句尾独立标点 token，修上一句）：
    prev text="…空气纸尿裤，家里宝宝还没有，"  words 末尾 …13纸尿裤 14， 15家里 16宝宝 17还 18没有 19，
    next text="家里宝宝还没有戒尿不湿的…"
    上一句 asrId=2 repair：keepWordIndices 保留 0…14，去掉 15…19（句尾重复及标点）
    cleanedText="…空气纸尿裤，"
    issues=["cross_boundary:家里宝宝还没有"]

    示例 5（半截 take + 下句重开，修上一句去句尾）：
    prev asrId=3="…穿出去完全不会尴尬，而且这个版是"  next asrId=4="而且料子是棉和莫代尔…"
    asrId=3 repair：keepWordIndices 保留至「尴尬」，去掉「，而且这个版是」
    cleanedText="…穿出去完全不会尴尬，"
    issues=["incomplete:而且这个版是"]

    示例 6（句尾半截，修本句去句尾）：
    asrId=4="…并且它版型都是这种基础百搭的嘛，颜色也很"  next asrId=5="嗯它的版型和颜色都是这种基础百搭的款…"
    asrId=4 repair：keepWordIndices 保留至「亲肤」，去掉「，颜色也很」（「颜色也很」为半截）
    cleanedText="…穿着就跟小婴儿的衣服一样特别的亲肤，"
    issues=["incomplete:颜色也很"]

    示例 7（句内口吃 + 孤立连接词，去掉句首「而且」）：
    text="而且料子料子是棉和…"  口吃去掉后若句首只剩「而且」且是重开 take 残留
    keepWordIndices 从「料子」起，不含 index 0「而且」
    cleanedText="料子是棉和…"
    issues=["stutter:料子料子", "incomplete:而且"]

    示例 8（句尾完整卖点 + 下句完整重说，裁本句重复卖点分句）：
    asrId=4="…亲肤，并且它版型都是这种基础百搭的嘛，"  next asrId=5="嗯它的版型和颜色都是这种基础百搭的款…"
    下一句完整重说「版型+颜色+基础百搭」→ 本句只保留面料独有信息
    asrId=4 repair：keepWordIndices 保留至「亲肤」，去掉「，并且它版型都是这种基础百搭的嘛，」
    cleanedText="…穿着就跟小婴儿的衣服一样特别的亲肤，"
    issues=["superseded:并且它版型都是这种基础百搭的嘛"]

    规则：
    1. repairs 数组须覆盖所有需要改动的 asrId；boundaryHints 中的 prevAsrId **必须**出现
    2. discard=true 时 keepWordIndices 可为空数组
    3. 只输出 JSON：{ "repairs": [ { "asrId", "cleanedText", "keepWordIndices", "issues", "discard" } ] }
    """

    private static let boundaryRetrySystemPrompt = """
    你是跨句边界去重专家。输入 boundaryMisses 列出系统检测仍存在的跨句重复；priorRepairs 是已生效的其它修复（勿重复输出无变化的 asrId）。

    任务：**仅**处理 boundaryMisses，为每个 prevAsrId 输出 repair：
    - keepWordIndices 必须去掉 prevSegment.words 句尾与 overlapText 对应的词（含句尾独立标点 token）
    - 由下一句 nextAsrId 保留完整句首；不要修改 nextAsrId（除非该 asrId 也在 priorRepairs 中有句内问题且你正在合并改动）
    - issues 必须含 cross_boundary:<overlapText>
    - cleanedText 由保留词拼接，不得编造新内容

    示例：
    prev words …13纸尿裤 14， 15家里 16宝宝 17还 18没有 19，
    overlapText="家里宝宝还没有"
    keepWordIndices=[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14]
    cleanedText="…空气纸尿裤，"
    issues=["cross_boundary:家里宝宝还没有"]

    只输出 JSON：{ "repairs": [ { "asrId", "cleanedText", "keepWordIndices", "issues", "discard" } ] }
    """

    private func remainingBoundaryHints(
        afterApplying response: LLMTranscriptRepairResponse,
        to transcripts: [VideoTranscript]
    ) -> [TranscriptBoundaryDeduper.Hint] {
        let applied = TranscriptSpeechRepairApplier.apply(response, to: transcripts).transcripts
        return TranscriptBoundaryDeduper.detectBoundaryHints(in: applied)
    }

    private func mergeRepairs(
        base: LLMTranscriptRepairResponse,
        additional: LLMTranscriptRepairResponse
    ) -> LLMTranscriptRepairResponse {
        var repairsById = Dictionary(uniqueKeysWithValues: base.repairs.map { ($0.asrId, $0) })
        for repair in additional.repairs {
            repairsById[repair.asrId] = repair
        }
        let merged = repairsById.values.sorted { $0.asrId < $1.asrId }
        return LLMTranscriptRepairResponse(repairs: merged)
    }

    private func buildRepairPayload(
        transcripts: [VideoTranscript],
        boundaryHints: [TranscriptBoundaryDeduper.Hint]
    ) -> String {
        let asrSegments = transcripts.flatMap { transcript in
            let ordered = transcript.segments.sorted { $0.startMs < $1.startMs }
            return ordered.enumerated().map { offset, segment in
                segmentPayload(segment, previous: offset > 0 ? ordered[offset - 1] : nil, next: offset + 1 < ordered.count ? ordered[offset + 1] : nil)
            }
        }

        var envelope: [String: Any] = [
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

        if !boundaryHints.isEmpty {
            envelope["boundaryHints"] = boundaryHints.map { hint in
                [
                    "prevAsrId": hint.prevAsrId,
                    "nextAsrId": hint.nextAsrId,
                    "overlapText": hint.overlapText,
                    "instruction": "修 prevAsrId 去掉句尾 overlapText，由下一句保留完整句首",
                ] as [String: Any]
            }
        }

        return jsonString(from: envelope)
    }

    private func buildBoundaryRetryPayload(
        transcripts: [VideoTranscript],
        misses: [TranscriptBoundaryDeduper.Hint],
        priorRepairs: LLMTranscriptRepairResponse
    ) -> String {
        let segmentsById = Dictionary(
            uniqueKeysWithValues: transcripts.flatMap(\.segments).map { ($0.id, $0) }
        )

        let boundaryMisses: [[String: Any]] = misses.compactMap { hint in
            guard let prev = segmentsById[hint.prevAsrId],
                  let next = segmentsById[hint.nextAsrId] else {
                return nil
            }
            return [
                "prevAsrId": hint.prevAsrId,
                "nextAsrId": hint.nextAsrId,
                "overlapText": hint.overlapText,
                "prevSegment": segmentPayload(prev, previous: nil, next: next),
                "nextSegment": [
                    "id": next.id,
                    "text": next.text,
                ],
            ] as [String: Any]
        }

        let envelope: [String: Any] = [
            "boundaryMisses": boundaryMisses,
            "priorRepairs": priorRepairs.repairs.map { repair in
                [
                    "asrId": repair.asrId,
                    "cleanedText": repair.cleanedText,
                    "keepWordIndices": repair.keepWordIndices,
                    "issues": repair.issues ?? [],
                    "discard": repair.discard ?? false,
                ] as [String: Any]
            },
        ]

        return jsonString(from: envelope)
    }

    private func segmentPayload(
        _ segment: TranscriptSegment,
        previous: TranscriptSegment?,
        next: TranscriptSegment?
    ) -> [String: Any] {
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

        if let previous {
            payload["prevSegment"] = [
                "id": previous.id,
                "text": previous.text,
            ]
        }
        if let next {
            payload["nextSegment"] = [
                "id": next.id,
                "text": next.text,
            ]
        }

        return payload
    }

    private func jsonString(from envelope: [String: Any]) -> String {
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
