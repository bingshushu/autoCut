import AutoCutCore
import XCTest

final class TranscriptRefinerTests: XCTestCase {
    func testRefineTrimsWordsOnLargeInternalGap() {
        let transcripts = [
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
                        words: [
                            TranscriptWord(text: "但", startMs: 22150, endMs: 22310),
                            TranscriptWord(text: "发", startMs: 22530, endMs: 22770),
                            TranscriptWord(text: "现", startMs: 23930, endMs: 24070),
                            TranscriptWord(text: "旗", startMs: 24070, endMs: 24170),
                        ]
                    ),
                ]
            ),
        ]

        let result = TranscriptRefiner().refine(transcripts)
        XCTAssertEqual(result.transcripts[0].segments[0].words.map(\.text), ["现", "旗"])
    }
}
