import AutoCutCore
import XCTest

final class WordSpeechAnalyzerTests: XCTestCase {
    func testTrimBeforeLargeGapKeepsWordsAfterPause() {
        let words = [
            TranscriptWord(text: "但", startMs: 22150, endMs: 22310),
            TranscriptWord(text: "我", startMs: 22310, endMs: 22530),
            TranscriptWord(text: "发", startMs: 22530, endMs: 22770),
            TranscriptWord(text: "现", startMs: 23930, endMs: 24070),
            TranscriptWord(text: "旗", startMs: 24070, endMs: 24170),
        ]
        let trimmed = WordSpeechAnalyzer.trimBeforeFirstLargeGap(words, threshold: 800)
        XCTAssertEqual(trimmed.map(\.text), ["现", "旗"])
    }

    func testDedupeStutterRemovesRepeatedCharacter() {
        let words = [
            TranscriptWord(text: "整", startMs: 0, endMs: 100),
            TranscriptWord(text: "整", startMs: 100, endMs: 200),
            TranscriptWord(text: "双", startMs: 200, endMs: 300),
        ]
        let deduped = WordSpeechAnalyzer.dedupeStutter(words)
        XCTAssertEqual(deduped.map(\.text), ["整", "双"])
    }

    func testEffectiveBoundsUsesLastWordEndPlusTailPad() {
        let segment = TranscriptSegment(
            id: 6,
            text: "店里卖的真的挺贵的。",
            startMs: 16390,
            endMs: 17650,
            videoFile: "a.MOV",
            words: [
                TranscriptWord(text: "店", startMs: 16390, endMs: 16530),
                TranscriptWord(text: "里", startMs: 16530, endMs: 16650),
                TranscriptWord(text: "卖", startMs: 16650, endMs: 16790),
                TranscriptWord(text: "的", startMs: 16790, endMs: 16930),
                TranscriptWord(text: "真", startMs: 16930, endMs: 17070),
                TranscriptWord(text: "的", startMs: 17070, endMs: 17190),
                TranscriptWord(text: "挺", startMs: 17190, endMs: 17310),
                TranscriptWord(text: "贵", startMs: 17310, endMs: 17390),
                TranscriptWord(text: "的", startMs: 17390, endMs: 17530),
                TranscriptWord(text: "。", startMs: 17530, endMs: 17650),
            ]
        )

        let bounds = WordSpeechAnalyzer.effectiveBounds(for: segment, refineWords: true)
        XCTAssertEqual(bounds.startMs, 16390, accuracy: 0.001)
        XCTAssertEqual(bounds.endMs, 17650, accuracy: 0.001)
        XCTAssertFalse(bounds.isIncompleteTake)
    }

    func testDetectsIncompleteTakeWhenTailSilenceIsLarge() {
        let segment = TranscriptSegment(
            id: 6,
            text: "店里卖的真",
            startMs: 16390,
            endMs: 18000,
            videoFile: "a.MOV",
            words: [
                TranscriptWord(text: "店", startMs: 16390, endMs: 16530),
                TranscriptWord(text: "真", startMs: 16930, endMs: 17070),
            ]
        )

        let bounds = WordSpeechAnalyzer.effectiveBounds(for: segment, refineWords: true)
        XCTAssertTrue(bounds.isIncompleteTake)
    }
}
