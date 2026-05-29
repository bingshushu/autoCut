import AutoCutCore
import Foundation
import XCTest

final class SegmentRefinerTests: XCTestCase {
    func testRefineSplitsMergedAsrIdsIntoSingleSentenceSegments() {
        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(id: 3, text: "kappa跑鞋补货了", startMs: 13000, endMs: 16000, videoFile: "a.MOV"),
                    TranscriptSegment(id: 4, text: "店里很贵", startMs: 16000, endMs: 18400, videoFile: "a.MOV"),
                ]
            ),
        ]

        let raw = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    scriptIndex: 0,
                    spokenText: "kappa跑鞋补货了",
                    videoFile: "a.MOV",
                    sourceStartMs: 13000,
                    sourceEndMs: 18400,
                    asrIds: [3, 4]
                ),
            ]
        )

        let refined = SegmentRefiner().refine(raw, transcripts: transcripts)
        XCTAssertEqual(refined.segments.count, 2)
        XCTAssertEqual(refined.segments[0].asrIds, [3])
        XCTAssertEqual(refined.segments[0].sourceStartMs, 13000)
        XCTAssertEqual(refined.segments[0].sourceEndMs, 16000)
        XCTAssertEqual(refined.segments[0].spokenText, "kappa跑鞋补货了")
        XCTAssertEqual(refined.segments[1].asrIds, [4])
        XCTAssertEqual(refined.segments[1].sourceStartMs, 16000)
        XCTAssertEqual(refined.segments[1].sourceEndMs, 18400)
        XCTAssertEqual(refined.segments[1].spokenText, "店里很贵")
    }

    func testRefineSplitsNonContiguousAsrIds() {
        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(id: 3, text: "开头", startMs: 13000, endMs: 16000, videoFile: "a.MOV"),
                    TranscriptSegment(id: 4, text: "中间", startMs: 16200, endMs: 17500, videoFile: "a.MOV"),
                    TranscriptSegment(id: 5, text: "结尾", startMs: 17700, endMs: 18400, videoFile: "a.MOV"),
                ]
            ),
        ]

        let raw = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    scriptIndex: 0,
                    videoFile: "a.MOV",
                    sourceStartMs: 13000,
                    sourceEndMs: 18400,
                    asrIds: [3, 5]
                ),
            ]
        )

        let refined = SegmentRefiner().refine(raw, transcripts: transcripts)
        XCTAssertEqual(refined.segments.count, 2)
        XCTAssertEqual(refined.segments[0].asrIds, [3])
        XCTAssertEqual(refined.segments[1].asrIds, [5])
    }
}
