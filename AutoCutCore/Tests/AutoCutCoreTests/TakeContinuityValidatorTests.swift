import AutoCutCore
import XCTest

final class TakeContinuityValidatorTests: XCTestCase {
    func testRecoversAdjacentScriptSentenceAfterFlagshipStore() throws {
        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(id: 10, text: "但我发现旗舰店里能便宜一半哈，", startMs: 22150, endMs: 25550, videoFile: "a.MOV"),
                    TranscriptSegment(id: 11, text: "官旗发货，", startMs: 25550, endMs: 26470, videoFile: "a.MOV"),
                    TranscriptSegment(id: 15, text: "不用担心会买到假的。", startMs: 30690, endMs: 31810, videoFile: "a.MOV"),
                ]
            ),
        ]

        let response = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "但我发现旗舰店里能便宜一半哈，",
                    videoFile: "a.MOV",
                    sourceStartMs: 22150,
                    sourceEndMs: 25550,
                    asrIds: [10]
                ),
                LLMCutPlanResponse.Segment(
                    order: 1,
                    spokenText: "不用担心会买到假的。",
                    videoFile: "a.MOV",
                    sourceStartMs: 30690,
                    sourceEndMs: 31810,
                    asrIds: [15]
                ),
            ],
            discarded: [
                LLMCutPlanResponse.Discarded(
                    videoFile: "a.MOV",
                    sourceStartMs: 25550,
                    sourceEndMs: 26470,
                    reason: "重拍 · 与 order 4 重复"
                ),
            ]
        )

        let result = TakeContinuityValidator().validate(response, transcripts: transcripts)
        let asrIds = result.response.segments.compactMap(\.asrIds).flatMap { $0 }

        XCTAssertTrue(asrIds.contains(10))
        XCTAssertTrue(asrIds.contains(11))
        XCTAssertTrue(asrIds.contains(15))
        XCTAssertEqual(result.recoveries.map(\.asrId), [11])
    }

    func testDoesNotRecoverDuplicateTakeWithSameText() {
        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(id: 0, text: "官旗发货，", startMs: 1000, endMs: 2000, videoFile: "a.MOV"),
                    TranscriptSegment(id: 1, text: "官旗发货，", startMs: 2000, endMs: 3000, videoFile: "a.MOV"),
                ]
            ),
        ]

        let response = LLMCutPlanResponse(
            segments: [
                LLMCutPlanResponse.Segment(
                    order: 0,
                    spokenText: "官旗发货，",
                    videoFile: "a.MOV",
                    sourceStartMs: 2000,
                    sourceEndMs: 3000,
                    asrIds: [1]
                ),
            ],
            discarded: [
                LLMCutPlanResponse.Discarded(
                    videoFile: "a.MOV",
                    sourceStartMs: 1000,
                    sourceEndMs: 2000,
                    reason: "重拍"
                ),
            ]
        )

        let result = TakeContinuityValidator().validate(response, transcripts: transcripts)
        XCTAssertEqual(result.recoveries.count, 0)
        XCTAssertEqual(result.response.segments.count, 1)
    }
}
