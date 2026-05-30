import AutoCutCore
import XCTest

final class SubtitlePhraseSplitterTests: XCTestCase {
    func testSplitsLongUtteranceAtCommasWithWords() {
        let phraseParts = [
            "天热了就别再给孩子穿那种又厚又闷的纸尿裤了，",
            "试试baby care这个又轻薄又透气，",
            "孩子穿着真的很舒服，",
            "而且大品牌的活动不常有哈",
        ]
        let words = words(from: phraseParts)
        let phrases = SubtitlePhraseSplitter.phrases(
            from: words,
            clipStartMs: 0,
            clipEndMs: 8090
        )

        XCTAssertEqual(phrases?.count, 4)
        XCTAssertEqual(phrases?[0].text, "天热了就别再给孩子穿那种又厚又闷的纸尿裤了")
        XCTAssertEqual(phrases?[1].text, "试试baby care这个又轻薄又透气")
        XCTAssertEqual(phrases?[2].text, "孩子穿着真的很舒服")
        XCTAssertEqual(phrases?[3].text, "而且大品牌的活动不常有哈")
        XCTAssertEqual(phrases?[0].sourceStartMs, 0)
        XCTAssertEqual(phrases?[3].sourceEndMs, 8090)
    }

    func testStandaloneCommaWordEndsPhrase() {
        let words: [TranscriptWord] = [
            TranscriptWord(text: "官旗发货", startMs: 0, endMs: 500),
            TranscriptWord(text: "，", startMs: 500, endMs: 530),
            TranscriptWord(text: "店里很贵", startMs: 600, endMs: 1200),
        ]

        let phrases = SubtitlePhraseSplitter.phrases(from: words, clipStartMs: 0, clipEndMs: 1200)

        XCTAssertEqual(phrases?.count, 2)
        XCTAssertEqual(phrases?[0].text, "官旗发货")
        XCTAssertEqual(phrases?[1].text, "店里很贵")
    }

    func testNoSplitWithoutPunctuationReturnsNil() {
        let words = [
            TranscriptWord(text: "口播一", startMs: 0, endMs: 1000),
        ]
        XCTAssertNil(SubtitlePhraseSplitter.phrases(from: words, clipStartMs: 0, clipEndMs: 1000))
        XCTAssertNil(
            SubtitlePhraseSplitter.phrases(
                from: "口播一",
                clipStartMs: 0,
                clipEndMs: 1000
            )
        )
    }

    func testTextFallbackSplitsProportionally() {
        let script = "天热了就别再给孩子穿那种又厚又闷的纸尿裤了，试试baby care这个又轻薄又透气，孩子穿着真的很舒服，而且大品牌的活动不常有哈"
        let phrases = SubtitlePhraseSplitter.phrases(
            from: script,
            clipStartMs: 0,
            clipEndMs: 8000
        )

        XCTAssertEqual(phrases?.count, 4)
        XCTAssertEqual(phrases?[0].text, "天热了就别再给孩子穿那种又厚又闷的纸尿裤了")
        XCTAssertEqual(phrases?.last?.sourceEndMs, 8000)

        let totalDuration = phrases!.reduce(0.0) { $0 + ($1.sourceEndMs - $1.sourceStartMs) }
        XCTAssertEqual(totalDuration, 8000, accuracy: 0.001)
    }

    func testPrefersWordSplitOverTextFallback() {
        let words = [
            TranscriptWord(text: "前半句，", startMs: 100, endMs: 500),
            TranscriptWord(text: "后半句", startMs: 600, endMs: 900),
        ]
        let phrases = SubtitlePhraseSplitter.phrases(
            scriptText: "ignored",
            words: words,
            clipStartMs: 0,
            clipEndMs: 900
        )

        XCTAssertEqual(phrases?.count, 2)
        XCTAssertEqual(phrases?[0].sourceStartMs, 100)
        XCTAssertEqual(phrases?[1].sourceStartMs, 600)
    }

    private func words(from phraseParts: [String]) -> [TranscriptWord] {
        var result: [TranscriptWord] = []
        var cursor = 0.0
        for part in phraseParts {
            let end = cursor + 2000
            result.append(TranscriptWord(text: part, startMs: cursor, endMs: end))
            cursor = end + 30
        }
        return result
    }
}
