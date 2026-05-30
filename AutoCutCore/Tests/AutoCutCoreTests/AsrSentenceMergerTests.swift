import AutoCutCore
import XCTest

final class AsrSentenceMergerTests: XCTestCase {
    func testMergesWordsWhenGapIsTenMillisecondsOrLess() {
        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 0,
                    text: "你好",
                    startMs: 0,
                    endMs: 100,
                    videoFile: "a.MOV",
                    words: [
                        TranscriptWord(text: "你", startMs: 0, endMs: 40),
                        TranscriptWord(text: "好", startMs: 50, endMs: 100),
                    ]
                ),
            ]
        )

        let merged = AsrSentenceMerger.merge(transcript)
        XCTAssertEqual(merged.segments.count, 1)
        XCTAssertEqual(merged.segments[0].text, "你好")
        XCTAssertEqual(merged.segments[0].words.count, 2)
    }

    func testSplitsWhenGapIsGreaterThanTenMilliseconds() {
        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 0,
                    text: "ab",
                    startMs: 0,
                    endMs: 100,
                    videoFile: "a.MOV",
                    words: [
                        TranscriptWord(text: "a", startMs: 0, endMs: 40),
                        TranscriptWord(text: "b", startMs: 51, endMs: 100),
                    ]
                ),
            ]
        )

        let merged = AsrSentenceMerger.merge(transcript)
        XCTAssertEqual(merged.segments.count, 2)
        XCTAssertEqual(merged.segments[0].text, "a")
        XCTAssertEqual(merged.segments[1].text, "b")
    }

    func testMergesAcrossOriginalSegmentBoundaries() {
        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 0,
                    text: "今天",
                    startMs: 0,
                    endMs: 100,
                    videoFile: "a.MOV",
                    words: [
                        TranscriptWord(text: "今", startMs: 0, endMs: 40),
                        TranscriptWord(text: "天", startMs: 50, endMs: 100),
                    ]
                ),
                TranscriptSegment(
                    id: 1,
                    text: "天气",
                    startMs: 105,
                    endMs: 200,
                    videoFile: "a.MOV",
                    words: [
                        TranscriptWord(text: "天", startMs: 105, endMs: 140),
                        TranscriptWord(text: "气", startMs: 150, endMs: 200),
                    ]
                ),
            ]
        )

        let merged = AsrSentenceMerger.merge(transcript)
        XCTAssertEqual(merged.segments.count, 1)
        XCTAssertEqual(merged.segments[0].text, "今天天气")
        XCTAssertEqual(merged.segments[0].words.count, 4)
    }

    func testUsesSegmentLevelBlocksWhenWordsMissing() {
        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(id: 0, text: "第一句", startMs: 0, endMs: 100, videoFile: "a.MOV"),
                TranscriptSegment(id: 1, text: "第二句", startMs: 120, endMs: 220, videoFile: "a.MOV"),
            ]
        )

        let merged = AsrSentenceMerger.merge(transcript)
        XCTAssertEqual(merged.segments.count, 2)
        XCTAssertEqual(merged.segments[0].text, "第一句")
        XCTAssertEqual(merged.segments[1].text, "第二句")
    }

    func testMergeAllTranscriptsRenumbersSegmentIDs() {
        let transcripts = [
            VideoTranscript(
                videoFile: "a.MOV",
                videoPath: "/tmp/a.MOV",
                segments: [
                    TranscriptSegment(
                        id: 99,
                        text: "a",
                        startMs: 0,
                        endMs: 10,
                        videoFile: "a.MOV",
                        words: [TranscriptWord(text: "a", startMs: 0, endMs: 10)]
                    ),
                ]
            ),
            VideoTranscript(
                videoFile: "b.MOV",
                videoPath: "/tmp/b.MOV",
                segments: [
                    TranscriptSegment(
                        id: 50,
                        text: "b",
                        startMs: 0,
                        endMs: 10,
                        videoFile: "b.MOV",
                        words: [TranscriptWord(text: "b", startMs: 0, endMs: 10)]
                    ),
                ]
            ),
        ]

        let merged = AsrSentenceMerger.merge(transcripts)
        XCTAssertEqual(merged[0].segments[0].id, 0)
        XCTAssertEqual(merged[1].segments[0].id, 1)
    }
}
