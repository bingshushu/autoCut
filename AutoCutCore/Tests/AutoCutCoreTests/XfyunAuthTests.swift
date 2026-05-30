import AutoCutCore
import XCTest

final class XfyunAuthTests: XCTestCase {
    func testStandardSignaMatchesDocExample() {
        let result = XfyunAuth.standardSigna(
            appId: "595f23df",
            secretKey: "d9f4aa7ea6d94faca62cd88a28fd5234",
            timestamp: 1_512_041_814
        )
        XCTAssertEqual(result.timestamp, 1_512_041_814)
        XCTAssertEqual(result.signa, "IrrzsJeOFk1NGfJHW6SkHUoN9CU=")
    }

    func testJavaURLEncodeMatchesDocExample() {
        XCTAssertEqual(
            XfyunAuth.javaURLEncode("2018-04-13T20:22:53+0800"),
            "2018-04-13T20%3A22%3A53%2B0800"
        )
        XCTAssertEqual(
            XfyunAuth.javaURLEncode("1分钟音频.mp3"),
            "1%E5%88%86%E9%92%9F%E9%9F%B3%E9%A2%91.mp3"
        )
    }

    func testLLMSignatureBaseStringSortsAndEncodes() {
        let params = [
            "accessKeyId": "testid",
            "appId": "app123",
            "dateTime": "2018-04-13T20:22:53+0800",
            "duration": "56352",
            "fileName": "1分钟音频.mp3",
            "fileSize": "397144",
            "language": "en",
            "signatureRandom": "abc123",
        ]
        let baseString = XfyunAuth.buildLLMSignatureBaseString(queryParams: params)
        XCTAssertTrue(baseString.hasPrefix("accessKeyId=testid&appId=app123&"))
        XCTAssertTrue(baseString.contains("dateTime=2018-04-13T20%3A22%3A53%2B0800"))
        let first = XfyunAuth.llmSignature(accessKeySecret: "secret", queryParams: params)
        let second = XfyunAuth.llmSignature(accessKeySecret: "secret", queryParams: params)
        XCTAssertEqual(first, second)
    }

    func testLLMCredentialHintDetectsAppIdInAccessKeyField() {
        let hint = XfyunAuth.llmCredentialHint(
            appId: "37f3f2b5",
            accessKeyId: "37f3f2b5",
            accessKeySecret: "abcdef0123456789abcdef0123456789"
        )
        XCTAssertNotNil(hint)
    }
}
