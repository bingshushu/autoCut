import AutoCutCore
import XCTest

final class AsrTextCleanerTests: XCTestCase {
    func testSubtitleTextStripsTrailingPunctuation() {
        XCTAssertEqual(
            AsrTextCleaner.subtitleText("家里宝宝还没有进尿不湿的，"),
            "家里宝宝还没有进尿不湿的"
        )
        XCTAssertEqual(AsrTextCleaner.subtitleText("官旗发货，"), "官旗发货")
        XCTAssertEqual(AsrTextCleaner.subtitleText("店里卖的真的挺贵的。"), "店里卖的真的挺贵的")
        XCTAssertEqual(AsrTextCleaner.subtitleText("试试baby care，"), "试试baby care")
        XCTAssertEqual(AsrTextCleaner.subtitleText("口播一"), "口播一")
    }

    func testSubtitleTextKeepsInternalPunctuation() {
        XCTAssertEqual(
            AsrTextCleaner.subtitleText("你看薄的就像 a 四纸一样，"),
            "你看薄的就像 a 四纸一样"
        )
    }
}
