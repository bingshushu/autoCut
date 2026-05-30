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
        XCTAssertEqual(plan.segments[0].sourceStartMs, 1000)
        XCTAssertEqual(plan.segments[0].sourceEndMs, 3000)
    }

    func testBuildCutPlanUsesSpokenText() {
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

    func testBuildCutPlanKeepsOneClipPerLLMSegmentWithMultipleAsrIds() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "合并选片",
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

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].asrIds, [0, 1])
        XCTAssertEqual(plan.segments[0].sourceStartMs, 1000)
        XCTAssertEqual(plan.segments[0].sourceEndMs, 3000)
    }

    func testBuildCutPlanFallsBackToAsrBoundsWhenLLMTimesCollapsed() {
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "baby care",
                    videoFile: "a.MOV",
                    sourceStartMs: 8530,
                    sourceEndMs: 8530,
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
                        TranscriptSegment(id: 1, text: "baby care", startMs: 3370, endMs: 8280, videoFile: "a.MOV"),
                    ]
                ),
            ],
            gapMs: 0
        )

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].sourceStartMs, 3370)
        XCTAssertEqual(plan.segments[0].sourceEndMs, 8280)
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
                    ]
                ),
            ],
            gapMs: 0
        )

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].sourceEndMs - plan.segments[0].sourceStartMs, 1060, accuracy: 0.001)
    }

    func testBuildCutPlanSplitsRepairedSegmentWithInternalStutterRemoval() {
        let prefixWords: [TranscriptWord] = [
            TranscriptWord(text: "家里", startMs: 17900, endMs: 18140),
            TranscriptWord(text: "宝宝", startMs: 18150, endMs: 18380),
            TranscriptWord(text: "还", startMs: 18390, endMs: 18460),
            TranscriptWord(text: "没有", startMs: 18470, endMs: 18740),
            TranscriptWord(text: "戒", startMs: 18750, endMs: 18860),
            TranscriptWord(text: "尿不湿", startMs: 18870, endMs: 19380),
            TranscriptWord(text: "的", startMs: 19390, endMs: 19500),
            TranscriptWord(text: "，", startMs: 19500, endMs: 19530),
        ]
        let tailWords: [TranscriptWord] = [
            TranscriptWord(text: "你们", startMs: 20470, endMs: 20700),
            TranscriptWord(text: "赶紧", startMs: 20710, endMs: 21020),
            TranscriptWord(text: "拿", startMs: 21030, endMs: 21180),
            TranscriptWord(text: "全家人", startMs: 21190, endMs: 21620),
            TranscriptWord(text: "的", startMs: 21630, endMs: 21700),
            TranscriptWord(text: "手机", startMs: 21710, endMs: 22020),
        ]
        let words = prefixWords + tailWords
        let clipRuns = [
            TranscriptClipRun(
                startMs: 17900,
                endMs: 19530,
                text: "家里宝宝还没有戒尿不湿的，",
                words: prefixWords
            ),
            TranscriptClipRun(
                startMs: 20470,
                endMs: 22020,
                text: "你们赶紧拿全家人的手机",
                words: tailWords
            ),
        ]

        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "家里宝宝还没有戒尿不湿的，你们赶紧拿全家人的手机",
                    videoFile: "a.MOV",
                    sourceStartMs: 17900,
                    sourceEndMs: 22020,
                    asrIds: [3]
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
                            id: 3,
                            text: "家里宝宝还没有戒尿不湿的，你们赶紧拿全家人的手机",
                            startMs: 17900,
                            endMs: 22020,
                            videoFile: "a.MOV",
                            words: words,
                            clipRuns: clipRuns
                        ),
                    ]
                ),
            ],
            gapMs: 0
        )

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].sourceStartMs, 17900)
        XCTAssertEqual(plan.segments[0].sourceEndMs, 19530)
        XCTAssertEqual(plan.segments[1].sourceStartMs, 20470)
        XCTAssertEqual(plan.segments[1].sourceEndMs, 22020)
        XCTAssertEqual(plan.segments[0].scriptText, "家里宝宝还没有戒尿不湿的，")
        XCTAssertEqual(plan.segments[1].scriptText, "你们赶紧拿全家人的手机")
    }

    func testBuildCutPlanPopulatesSubtitlePhrasesForPunctuation() {
        let words: [TranscriptWord] = [
            TranscriptWord(text: "天热了就别再给孩子穿那种又厚又闷的纸尿裤了，", startMs: 0, endMs: 2000),
            TranscriptWord(text: "试试baby care这个又轻薄又透气，", startMs: 2030, endMs: 4030),
            TranscriptWord(text: "孩子穿着真的很舒服，", startMs: 4060, endMs: 6060),
            TranscriptWord(text: "而且大品牌的活动不常有哈", startMs: 6090, endMs: 8090),
        ]
        let llm = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: words.map(\.text).joined(),
                    videoFile: "a.MOV",
                    sourceStartMs: 0,
                    sourceEndMs: 8090,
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
                            text: words.map(\.text).joined(),
                            startMs: 0,
                            endMs: 8090,
                            videoFile: "a.MOV",
                            words: words
                        ),
                    ]
                ),
            ],
            gapMs: 0
        )

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].subtitlePhrases?.count, 4)
        XCTAssertEqual(plan.segments[0].subtitlePhrases?[1].text, "试试baby care这个又轻薄又透气")
    }
}
