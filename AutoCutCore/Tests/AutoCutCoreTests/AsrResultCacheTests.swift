import AutoCutCore
import XCTest

final class AsrResultCacheTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDirectory)
        super.tearDown()
    }

    func testSaveAndLoadRoundTrip() throws {
        let cache = AsrResultCache(cacheDirectory: tempDirectory)
        let response = AsrTranscribeResponse(
            segments: [
                AsrRemoteSegment(text: "你好", startMs: 0, endMs: 100, words: nil),
            ],
            fullText: "你好",
            engine: "ifasr_llm",
            paraformerRaw: nil
        )

        try cache.save(videoFile: "demo.MOV", engine: .ifasrLLM, response: response)
        let loaded = cache.load(videoFile: "demo.MOV", engine: .ifasrLLM)

        XCTAssertEqual(loaded?.fullText, "你好")
        XCTAssertEqual(loaded?.segments.count, 1)
        XCTAssertEqual(loaded?.segments[0].text, "你好")
    }

    func testDifferentEnginesDoNotShareCache() throws {
        let cache = AsrResultCache(cacheDirectory: tempDirectory)
        let llmResponse = AsrTranscribeResponse(
            segments: [AsrRemoteSegment(text: "llm", startMs: 0, endMs: 10, words: nil)],
            fullText: "llm",
            engine: "ifasr_llm",
            paraformerRaw: nil
        )
        try cache.save(videoFile: "demo.MOV", engine: .ifasrLLM, response: llmResponse)

        XCTAssertNil(cache.load(videoFile: "demo.MOV", engine: .paraformer))
        XCTAssertNotNil(cache.load(videoFile: "demo.MOV", engine: .ifasrLLM))
    }

    func testMissingCacheReturnsNil() {
        let cache = AsrResultCache(cacheDirectory: tempDirectory)
        XCTAssertNil(cache.load(videoFile: "missing.MOV", engine: .ifasrStandard))
    }
}
