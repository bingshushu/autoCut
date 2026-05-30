import AutoCutCore
import XCTest

final class TranscriptBoundaryDeduperTests: XCTestCase {
    func testRemovesShuadaoRuguoFromPreviousSegment() {
        let prevWords: [TranscriptWord] = [
            TranscriptWord(text: "活动", startMs: 1000, endMs: 1300),
            TranscriptWord(text: "不", startMs: 1310, endMs: 1400),
            TranscriptWord(text: "常有", startMs: 1410, endMs: 1700),
            TranscriptWord(text: "哈", startMs: 1710, endMs: 1800),
            TranscriptWord(text: "，", startMs: 1800, endMs: 1830),
            TranscriptWord(text: "刷", startMs: 1840, endMs: 2000),
            TranscriptWord(text: "到", startMs: 2010, endMs: 2200),
            TranscriptWord(text: "如果", startMs: 2210, endMs: 2500),
        ]
        let nextWords: [TranscriptWord] = [
            TranscriptWord(text: "刷", startMs: 2600, endMs: 2760),
            TranscriptWord(text: "到", startMs: 2770, endMs: 2960),
            TranscriptWord(text: "如果", startMs: 2970, endMs: 3200),
            TranscriptWord(text: "还", startMs: 3210, endMs: 3300),
            TranscriptWord(text: "能", startMs: 3310, endMs: 3400),
        ]

        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 29,
                    text: "活动不常有哈，刷到如果",
                    startMs: 1000,
                    endMs: 2500,
                    videoFile: "a.MOV",
                    words: prevWords
                ),
                TranscriptSegment(
                    id: 30,
                    text: "刷到如果还能",
                    startMs: 2600,
                    endMs: 3400,
                    videoFile: "a.MOV",
                    words: nextWords
                ),
            ]
        )

        let result = TranscriptBoundaryDeduper.dedupeAdjacentBoundaries(in: [transcript])[0]
        let prev = result.segments[0]
        let next = result.segments[1]

        XCTAssertEqual(prev.text, "活动不常有哈，")
        XCTAssertEqual(prev.words.map(\.text).joined(), "活动不常有哈，")
        XCTAssertEqual(next.text, "刷到如果还能")
        XCTAssertEqual(
            TranscriptBoundaryDeduper.longestSuffixPrefixWordOverlap(prevWords: prevWords, nextWords: nextWords),
            3
        )
    }

    func testRemovesJialiBaobaoFromPreviousSegment() {
        let prevWords: [TranscriptWord] = [
            TranscriptWord(text: "纸尿裤", startMs: 1000, endMs: 1500),
            TranscriptWord(text: "，", startMs: 1500, endMs: 1530),
            TranscriptWord(text: "家里", startMs: 1540, endMs: 1800),
            TranscriptWord(text: "宝宝", startMs: 1810, endMs: 2050),
            TranscriptWord(text: "还", startMs: 2060, endMs: 2140),
            TranscriptWord(text: "没有", startMs: 2150, endMs: 2400),
        ]
        let nextWords: [TranscriptWord] = [
            TranscriptWord(text: "家里", startMs: 2500, endMs: 2760),
            TranscriptWord(text: "宝宝", startMs: 2770, endMs: 3010),
            TranscriptWord(text: "还", startMs: 3020, endMs: 3100),
            TranscriptWord(text: "没有", startMs: 3110, endMs: 3360),
            TranscriptWord(text: "戒", startMs: 3370, endMs: 3480),
        ]

        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 2,
                    text: "纸尿裤，家里宝宝还没有",
                    startMs: 1000,
                    endMs: 2400,
                    videoFile: "a.MOV",
                    words: prevWords
                ),
                TranscriptSegment(
                    id: 3,
                    text: "家里宝宝还没有戒",
                    startMs: 2500,
                    endMs: 3480,
                    videoFile: "a.MOV",
                    words: nextWords
                ),
            ]
        )

        let result = TranscriptBoundaryDeduper.dedupeAdjacentBoundaries(in: [transcript])[0]

        XCTAssertEqual(result.segments[0].text, "纸尿裤，")
        XCTAssertEqual(result.segments[1].text, "家里宝宝还没有戒")
    }

    func testApplierRunsBoundaryDedupeWithoutLLMRepair() {
        let prevWords: [TranscriptWord] = [
            TranscriptWord(text: "哈", startMs: 100, endMs: 200),
            TranscriptWord(text: "刷", startMs: 210, endMs: 300),
            TranscriptWord(text: "到", startMs: 310, endMs: 400),
            TranscriptWord(text: "如果", startMs: 410, endMs: 500),
        ]
        let nextWords: [TranscriptWord] = [
            TranscriptWord(text: "刷", startMs: 600, endMs: 690),
            TranscriptWord(text: "到", startMs: 700, endMs: 790),
            TranscriptWord(text: "如果", startMs: 800, endMs: 900),
        ]

        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(id: 1, text: "哈刷到如果", startMs: 100, endMs: 500, videoFile: "a.MOV", words: prevWords),
                TranscriptSegment(id: 2, text: "刷到如果", startMs: 600, endMs: 900, videoFile: "a.MOV", words: nextWords),
            ]
        )

        let result = TranscriptSpeechRepairApplier.apply(LLMTranscriptRepairResponse(repairs: []), to: [transcript])
        XCTAssertEqual(result.transcripts[0].segments[0].text, "哈")
    }
}
