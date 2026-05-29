import XCTest
@testable import AutoCutCore

final class LLMRequestSupportTests: XCTestCase {
    func testWrapNetworkConnectionLostIsRetryable() {
        let failure = LLMRequestSupport.wrap(URLError(.networkConnectionLost))
        XCTAssertTrue(failure.isRetryable)
        XCTAssertEqual(failure.category, .network)
        XCTAssertTrue(failure.message.contains("连接中断"))
    }

    func testWrapHTTP401IsNotRetryable() {
        let failure = LLMRequestSupport.httpFailure(statusCode: 401, body: "{\"error\":\"invalid key\"}")
        XCTAssertFalse(failure.isRetryable)
        XCTAssertEqual(failure.category, .httpClient)
    }

    func testWrapHTTP503IsRetryable() {
        let failure = LLMRequestSupport.httpFailure(statusCode: 503, body: "busy")
        XCTAssertTrue(failure.isRetryable)
        XCTAssertEqual(failure.category, .httpServer)
    }

    func testUserFacingMessageIncludesAttemptCount() {
        let failure = LLMRequestSupport.wrap(URLError(.timedOut))
        let message = LLMRequestSupport.userFacingMessage(failure: failure, attempts: 3)
        XCTAssertTrue(message.contains("已自动重试 3 次"))
        XCTAssertTrue(message.contains("超时"))
    }

    func testPipelineFallbackReasonFromAlignmentFailed() {
        let error = AutoCutError.alignmentFailed("DeepSeek 网络异常（已自动重试 3 次）：连接中断")
        let reason = LLMRequestSupport.pipelineFallbackReason(for: error)
        XCTAssertTrue(reason.contains("ASR 顺序回退"))
        XCTAssertTrue(reason.contains("连接中断"))
    }
}
