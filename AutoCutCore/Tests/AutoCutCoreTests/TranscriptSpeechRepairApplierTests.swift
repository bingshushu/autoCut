import AutoCutCore
import XCTest

final class TranscriptSpeechRepairApplierTests: XCTestCase {
    func testRemovesStutterByWordIndices() {
        let words: [TranscriptWord] = [
            TranscriptWord(text: "刷", startMs: 140650, endMs: 140880),
            TranscriptWord(text: "到", startMs: 140890, endMs: 141320),
            TranscriptWord(text: "刷", startMs: 141330, endMs: 141560),
            TranscriptWord(text: "到", startMs: 141570, endMs: 141800),
            TranscriptWord(text: "如果", startMs: 141810, endMs: 142000),
            TranscriptWord(text: "还", startMs: 142010, endMs: 142160),
        ]

        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 30,
                    text: "刷到刷到如果还",
                    startMs: 140650,
                    endMs: 142160,
                    videoFile: "a.MOV",
                    words: words
                ),
            ]
        )

        let response = LLMTranscriptRepairResponse(
            repairs: [
                .init(
                    asrId: 30,
                    cleanedText: "刷到如果还",
                    keepWordIndices: [0, 1, 4, 5],
                    issues: ["stutter:刷到刷到"]
                ),
            ]
        )

        let result = TranscriptSpeechRepairApplier.apply(response, to: [transcript])
        let segment = result.transcripts[0].segments[0]

        XCTAssertEqual(segment.text, "刷到如果还")
        XCTAssertEqual(segment.words.count, 4)
        XCTAssertEqual(segment.words.map(\.text).joined(), "刷到如果还")
        XCTAssertEqual(segment.startMs, 141330)
        XCTAssertEqual(segment.endMs, 142160)
        XCTAssertNil(segment.clipRuns)
        XCTAssertTrue(result.discardedRepairIds.isEmpty)
    }

    func testPrefersLaterStutterOccurrenceAcrossCommaBoundary() {
        let words: [TranscriptWord] = [
            TranscriptWord(text: "家里", startMs: 17900, endMs: 18140),
            TranscriptWord(text: "宝宝", startMs: 18150, endMs: 18380),
            TranscriptWord(text: "还", startMs: 18390, endMs: 18460),
            TranscriptWord(text: "没有", startMs: 18470, endMs: 18740),
            TranscriptWord(text: "戒", startMs: 18750, endMs: 18860),
            TranscriptWord(text: "尿不湿", startMs: 18870, endMs: 19380),
            TranscriptWord(text: "的", startMs: 19390, endMs: 19500),
            TranscriptWord(text: "，", startMs: 19500, endMs: 19530),
            TranscriptWord(text: "你们", startMs: 19510, endMs: 19780),
            TranscriptWord(text: "赶紧", startMs: 19790, endMs: 20140),
            TranscriptWord(text: "拿", startMs: 20150, endMs: 20460),
            TranscriptWord(text: "你们", startMs: 20470, endMs: 20700),
            TranscriptWord(text: "赶紧", startMs: 20710, endMs: 21020),
            TranscriptWord(text: "拿", startMs: 21030, endMs: 21180),
            TranscriptWord(text: "全家人", startMs: 21190, endMs: 21620),
            TranscriptWord(text: "的", startMs: 21630, endMs: 21700),
            TranscriptWord(text: "手机", startMs: 21710, endMs: 22020),
            TranscriptWord(text: "多", startMs: 22030, endMs: 22140),
            TranscriptWord(text: "薅", startMs: 22150, endMs: 22280),
            TranscriptWord(text: "几", startMs: 22290, endMs: 22380),
            TranscriptWord(text: "单", startMs: 22390, endMs: 22520),
            TranscriptWord(text: "，", startMs: 22530, endMs: 22560),
        ]

        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 3,
                    text: "家里宝宝还没有戒尿不湿的，你们赶紧拿你们赶紧拿全家人的手机多薅几单，",
                    startMs: 17900,
                    endMs: 22560,
                    videoFile: "a.MOV",
                    words: words
                ),
            ]
        )

        let response = LLMTranscriptRepairResponse(
            repairs: [
                .init(
                    asrId: 3,
                    cleanedText: "家里宝宝还没有戒尿不湿的，你们赶紧拿全家人的手机多薅几单，",
                    keepWordIndices: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 14, 15, 16, 17, 18, 19, 20, 21],
                    issues: ["stutter:你们赶紧拿", "incomplete:这是专"]
                ),
            ]
        )

        let result = TranscriptSpeechRepairApplier.apply(response, to: [transcript])
        let segment = result.transcripts[0].segments[0]

        XCTAssertEqual(segment.text, "家里宝宝还没有戒尿不湿的，你们赶紧拿全家人的手机多薅几单，")
        XCTAssertEqual(segment.clipRuns?.count, 2)
        XCTAssertEqual(segment.clipRuns?[0].text, "家里宝宝还没有戒尿不湿的，")
        XCTAssertEqual(segment.clipRuns?[0].endMs, 19530)
        XCTAssertEqual(segment.clipRuns?[1].text, "你们赶紧拿全家人的手机多薅几单，")
        XCTAssertEqual(segment.clipRuns?[1].startMs, 20470)
    }

    func testRemovesRepeatedPhraseAndTruncatesIncompleteTail() {
        let words: [TranscriptWord] = [
            TranscriptWord(text: "你们", startMs: 19510, endMs: 19780),
            TranscriptWord(text: "赶紧", startMs: 19790, endMs: 20140),
            TranscriptWord(text: "拿", startMs: 20150, endMs: 20460),
            TranscriptWord(text: "你们", startMs: 20470, endMs: 20700),
            TranscriptWord(text: "赶紧", startMs: 20710, endMs: 21020),
            TranscriptWord(text: "拿", startMs: 21030, endMs: 21180),
            TranscriptWord(text: "全家人", startMs: 21190, endMs: 21620),
            TranscriptWord(text: "的", startMs: 21630, endMs: 21700),
            TranscriptWord(text: "手机", startMs: 21710, endMs: 22020),
            TranscriptWord(text: "多", startMs: 22030, endMs: 22140),
            TranscriptWord(text: "薅", startMs: 22150, endMs: 22280),
            TranscriptWord(text: "几", startMs: 22290, endMs: 22380),
            TranscriptWord(text: "单", startMs: 22390, endMs: 22520),
            TranscriptWord(text: "，", startMs: 22530, endMs: 22560),
            TranscriptWord(text: "这是", startMs: 22570, endMs: 22820),
            TranscriptWord(text: "专", startMs: 22830, endMs: 23900),
        ]

        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 3,
                    text: "你们赶紧拿你们赶紧拿全家人的手机多薅几单，这是专",
                    startMs: 19510,
                    endMs: 23900,
                    videoFile: "a.MOV",
                    words: words
                ),
            ]
        )

        let response = LLMTranscriptRepairResponse(
            repairs: [
                .init(
                    asrId: 3,
                    cleanedText: "你们赶紧拿全家人的手机多薅几单，",
                    keepWordIndices: [0, 1, 2, 6, 7, 8, 9, 10, 11, 12, 13],
                    issues: ["stutter:你们赶紧拿", "incomplete:这是专"]
                ),
            ]
        )

        let result = TranscriptSpeechRepairApplier.apply(response, to: [transcript])
        let segment = result.transcripts[0].segments[0]

        XCTAssertEqual(segment.text, "你们赶紧拿全家人的手机多薅几单，")
        XCTAssertEqual(segment.words.count, 11)
        XCTAssertEqual(segment.startMs, 20470)
        XCTAssertEqual(segment.endMs, 22560)
        XCTAssertNil(segment.clipRuns)
    }

    func testDiscardRemovesSegment() {
        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 9,
                    text: "这是专",
                    startMs: 100,
                    endMs: 200,
                    videoFile: "a.MOV",
                    words: [
                        TranscriptWord(text: "这是", startMs: 100, endMs: 150),
                        TranscriptWord(text: "专", startMs: 151, endMs: 200),
                    ]
                ),
            ]
        )

        let response = LLMTranscriptRepairResponse(
            repairs: [
                .init(
                    asrId: 9,
                    cleanedText: "",
                    keepWordIndices: [],
                    issues: ["incomplete"],
                    discard: true
                ),
            ]
        )

        let result = TranscriptSpeechRepairApplier.apply(response, to: [transcript])
        XCTAssertTrue(result.transcripts[0].segments.isEmpty)
        XCTAssertEqual(result.discardedRepairIds, [9])
    }

    func testInvalidIndicesKeepOriginalSegment() {
        let transcript = VideoTranscript(
            videoFile: "a.MOV",
            videoPath: "/tmp/a.MOV",
            segments: [
                TranscriptSegment(
                    id: 1,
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

        let response = LLMTranscriptRepairResponse(
            repairs: [
                .init(asrId: 1, cleanedText: "你好", keepWordIndices: [0, 0, 1]),
            ]
        )

        let result = TranscriptSpeechRepairApplier.apply(response, to: [transcript])
        XCTAssertEqual(result.transcripts[0].segments[0].text, "你好")
        XCTAssertEqual(result.transcripts[0].segments[0].startMs, 0)
    }
}
