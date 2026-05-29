import AutoCutCore
import XCTest

final class EditPlannerTests: XCTestCase {
    func testBuildCutPlanPreservesLLMSegmentCount() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "第一句 ASR",
                    videoFile: "a.MOV",
                    sourceStartMs: 1000,
                    sourceEndMs: 3000
                ),
                LLMCutPlanResponse.Segment(
                    order: 1,
                    spokenText: "第二句 ASR",
                    videoFile: "a.MOV",
                    sourceStartMs: 5000,
                    sourceEndMs: 7000
                ),
            ]
        )

        let plan = EditPlanner().buildCutPlan(
            llmResponse: llm,
            transcripts: [
                VideoTranscript(
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    segments: []
                ),
            ],
            gapMs: 250
        )
        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments.map(\.scriptIndex), [0, 1])
    }

    func testBuildCutPlanUsesASRTextFromSpokenText() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "kappa跑鞋补货了，店里很贵。",
                    videoFile: "a.MOV",
                    sourceStartMs: 13000,
                    sourceEndMs: 18400,
                    asrIds: [1]
                ),
            ]
        )

        let plan = EditPlanner().buildCutPlan(
            llmResponse: llm,
            transcripts: [
                VideoTranscript(
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    segments: [
                        TranscriptSegment(
                            id: 1,
                            text: "卡把包厚的流金融化",
                            startMs: 13000,
                            endMs: 18400,
                            videoFile: "a.MOV"
                        ),
                    ]
                ),
            ],
            gapMs: 250
        )

        XCTAssertEqual(plan.segments.first?.scriptText, "kappa跑鞋补货了，店里很贵。")
    }

    func testBuildCutPlanFallsBackToAsrIdsWhenSpokenTextMissing() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    videoFile: "a.MOV",
                    sourceStartMs: 1000,
                    sourceEndMs: 3000,
                    asrIds: [0, 1]
                ),
            ]
        )

        let plan = EditPlanner().buildCutPlan(
            llmResponse: llm,
            transcripts: [
                VideoTranscript(
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    segments: [
                        TranscriptSegment(id: 0, text: "第一句", startMs: 1000, endMs: 2000, videoFile: "a.MOV"),
                        TranscriptSegment(id: 1, text: "第二句", startMs: 2000, endMs: 3000, videoFile: "a.MOV"),
                    ]
                ),
            ],
            gapMs: 250
        )

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].scriptText, "第一句")
        XCTAssertEqual(plan.segments[1].scriptText, "第二句")
    }

    func testBuildCutPlanCreatesOneClipPerSelectedAsrId() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "卡帕这双爆火的流金跑鞋终于是补货了你们千万别去线下挨仔了店里卖的真挺贵的但我发现关琪这里但我发现旗舰店这里能便宜一半",
                    videoFile: "a.MOV",
                    sourceStartMs: 14039.999961853027,
                    sourceEndMs: 26159.99984741211,
                    asrIds: [2, 3, 4, 5, 8]
                ),
            ]
        )

        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(id: 2, text: "卡帕这双爆火的流金跑鞋终于是补货了", startMs: 14039.999961853027, endMs: 15439.9995803833, videoFile: "a.MOV"),
                    TranscriptSegment(id: 3, text: "你们千万别去线下挨仔了", startMs: 15760.000228881836, endMs: 16979.999542236328, videoFile: "a.MOV"),
                    TranscriptSegment(id: 4, text: "店里卖的真挺贵的", startMs: 17139.999389648438, endMs: 18239.999771118164, videoFile: "a.MOV"),
                    TranscriptSegment(id: 5, text: "但我发现关琪这里", startMs: 18559.999465942383, endMs: 19500, videoFile: "a.MOV"),
                    TranscriptSegment(id: 6, text: "但我发现旗舰", startMs: 19719.999313354492, endMs: 21540.000915527344, videoFile: "a.MOV"),
                    TranscriptSegment(id: 7, text: "但我发现旗舰", startMs: 21719.999313354492, endMs: 22700.000762939453, videoFile: "a.MOV"),
                    TranscriptSegment(id: 8, text: "但我发现旗舰店这里能便宜一半", startMs: 24760.000228881836, endMs: 26159.99984741211, videoFile: "a.MOV"),
                ]
            ),
        ]

        let plan = EditPlanner().buildCutPlan(
            llmResponse: llm,
            transcripts: transcripts,
            gapMs: 250
        )

        XCTAssertEqual(plan.segments.count, 5)
        XCTAssertEqual(plan.segments.map(\.scriptText), [
            "卡帕这双爆火的流金跑鞋终于是补货了",
            "你们千万别去线下挨仔了",
            "店里卖的真挺贵的",
            "但我发现关琪这里",
            "但我发现旗舰店这里能便宜一半",
        ])
        XCTAssertEqual(plan.segments.map { $0.asrIds ?? [] }, [[2], [3], [4], [5], [8]])
    }

    func testFallbackPlanFromASRUsesSegmentText() {
        let plan = EditPlanner().fallbackPlanFromASR(
            transcripts: [
                VideoTranscript(
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    segments: [
                        TranscriptSegment(id: 0, text: "口播一", startMs: 0, endMs: 2000, videoFile: "a.MOV"),
                        TranscriptSegment(id: 1, text: "口播二", startMs: 3000, endMs: 5000, videoFile: "a.MOV"),
                    ]
                ),
            ],
            gapMs: 250
        )

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].scriptText, "口播一")
        XCTAssertEqual(plan.segments[1].scriptText, "口播二")
    }

    func testBuildCutPlanKeepsShortLLMSelectedSentence() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "趁现在还是活动价，",
                    videoFile: "a.MOV",
                    sourceStartMs: 138050,
                    sourceEndMs: 139110,
                    asrIds: [69]
                ),
                LLMCutPlanResponse.Segment(
                    order: 1,
                    spokenText: "真的可以拿下。",
                    videoFile: "a.MOV",
                    sourceStartMs: 139110,
                    sourceEndMs: 139895,
                    asrIds: [70]
                ),
            ]
        )

        let plan = EditPlanner().buildCutPlan(
            llmResponse: llm,
            transcripts: [
                VideoTranscript(
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    segments: [
                        TranscriptSegment(id: 69, text: "趁现在还是活动价，", startMs: 138050, endMs: 139110, videoFile: "a.MOV"),
                        TranscriptSegment(id: 70, text: "真的可以拿下。", startMs: 139110, endMs: 139895, videoFile: "a.MOV"),
                    ]
                ),
            ],
            gapMs: 0
        )

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments.last?.scriptText, "真的可以拿下。")
        XCTAssertEqual(plan.segments.last?.asrIds, [70])
        let last = plan.segments.last!
        XCTAssertEqual(last.sourceEndMs - last.sourceStartMs, 785, accuracy: 0.001)
    }

    func testBuildCutPlanTrimsLargeGapInsideSegment() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "但我发现旗舰店里能便宜一半哈，",
                    videoFile: "a.MOV",
                    sourceStartMs: 22150,
                    sourceEndMs: 25550,
                    asrIds: [10]
                ),
            ]
        )

        let words = [
            TranscriptWord(text: "但", startMs: 22150, endMs: 22310),
            TranscriptWord(text: "发", startMs: 22530, endMs: 22770),
            TranscriptWord(text: "现", startMs: 23930, endMs: 24070),
            TranscriptWord(text: "旗", startMs: 24070, endMs: 24170),
            TranscriptWord(text: "，", startMs: 25490, endMs: 25550),
        ]
        let refined = TranscriptRefiner().refine([
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(
                        id: 10,
                        text: "但我发现旗舰店里能便宜一半哈，",
                        startMs: 22150,
                        endMs: 25550,
                        videoFile: "a.MOV",
                        words: words
                    ),
                ]
            ),
        ]).transcripts

        let plan = EditPlanner().buildCutPlan(
            llmResponse: llm,
            transcripts: refined,
            gapMs: 0
        )

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertGreaterThanOrEqual(plan.segments[0].sourceStartMs, 23930)
    }
}
