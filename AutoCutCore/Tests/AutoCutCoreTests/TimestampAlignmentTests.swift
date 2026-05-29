import AutoCutCore
import XCTest

final class TimestampAlignmentTests: XCTestCase {
    func testShouldAlignRespectsMode() async {
        let offSettings = AppSettings(forcedAlignMode: .off)
        let offService = TimestampAlignmentService(settings: offSettings)
        let offResult = await offService.shouldAlign()
        XCTAssertFalse(offResult)

        let remoteSettings = AppSettings(forcedAlignMode: .remote)
        let remoteService = TimestampAlignmentService(settings: remoteSettings)
        let remoteResult = await remoteService.shouldAlign()
        XCTAssertTrue(remoteResult)
    }
}
