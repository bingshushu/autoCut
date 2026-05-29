import AutoCutCore
import XCTest

final class ClipDiagnosticsBuilderTests: XCTestCase {
    func testFlagsLargeJumpAndRecoveredClip() {
        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(id: 6, text: "店里卖的真的挺贵的。", startMs: 16390, endMs: 17650, videoFile: "a.MOV"),
                    TranscriptSegment(id: 10, text: "但我发现旗舰店里能便宜一半哈，", startMs: 22150, endMs: 25550, videoFile: "a.MOV"),
                    TranscriptSegment(id: 11, text: "官旗发货，", startMs: 25550, endMs: 26470, videoFile: "a.MOV"),
                ]
            ),
        ]

        let plan = CutPlan(
            segments: [
                CutSegment(
                    scriptIndex: 2,
                    scriptText: "店里卖的真的挺贵的。",
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    sourceStartMs: 16390,
                    sourceEndMs: 17650,
                    asrIds: [6]
                ),
                CutSegment(
                    scriptIndex: 3,
                    scriptText: "但我发现旗舰店里能便宜一半哈，",
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    sourceStartMs: 22150,
                    sourceEndMs: 25550,
                    asrIds: [10]
                ),
                CutSegment(
                    scriptIndex: 4,
                    scriptText: "官旗发货，",
                    videoFile: "a.MOV",
                    videoPath: "/tmp/a.MOV",
                    sourceStartMs: 25550,
                    sourceEndMs: 26470,
                    asrIds: [11]
                ),
            ]
        )

        let report = ClipDiagnosticsBuilder.build(
            plan: plan,
            transcripts: transcripts,
            recoveries: [
                TakeContinuityValidator.RecoveryRecord(
                    asrId: 11,
                    spokenText: "官旗发货，",
                    afterAsrId: 10,
                    reason: "continuity recovered"
                ),
            ]
        )

        XCTAssertTrue(report.clips[1].flags.contains("largeJump"))
        XCTAssertTrue(report.clips[2].flags.contains("recoveredFromDiscard"))
    }
}
