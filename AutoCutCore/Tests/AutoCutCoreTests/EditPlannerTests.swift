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
}
