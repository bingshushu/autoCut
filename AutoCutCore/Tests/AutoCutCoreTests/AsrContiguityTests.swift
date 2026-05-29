import AutoCutCore
import XCTest

final class AsrContiguityTests: XCTestCase {
    func testGroupsSplitWhenExcludedAsrBetweenSelectedIds() {
        let pool = [
            TranscriptSegment(id: 2, text: "开场一", startMs: 14000, endMs: 15400, videoFile: "a.MOV"),
            TranscriptSegment(id: 3, text: "开场二", startMs: 15760, endMs: 16980, videoFile: "a.MOV"),
            TranscriptSegment(id: 4, text: "开场三", startMs: 17140, endMs: 18240, videoFile: "a.MOV"),
            TranscriptSegment(id: 5, text: "但我发现关琪这里", startMs: 18560, endMs: 19500, videoFile: "a.MOV"),
            TranscriptSegment(id: 6, text: "但我发现旗舰", startMs: 19720, endMs: 21540, videoFile: "a.MOV"),
            TranscriptSegment(id: 7, text: "但我发现旗舰", startMs: 21720, endMs: 22700, videoFile: "a.MOV"),
            TranscriptSegment(id: 8, text: "但我发现旗舰店这里能便宜一半", startMs: 24760, endMs: 26160, videoFile: "a.MOV"),
        ]

        let groups = AsrContiguity.groups(selectedIds: [2, 3, 4, 5, 8], pool: pool)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].asrIds, [2, 3, 4, 5])
        XCTAssertEqual(groups[1].asrIds, [8])
    }

    func testGroupsStaySingleWhenContiguous() {
        let pool = [
            TranscriptSegment(id: 13, text: "a", startMs: 36300, endMs: 38380, videoFile: "a.MOV"),
            TranscriptSegment(id: 14, text: "b", startMs: 38520, endMs: 39520, videoFile: "a.MOV"),
            TranscriptSegment(id: 15, text: "c", startMs: 39620, endMs: 41440, videoFile: "a.MOV"),
        ]

        let groups = AsrContiguity.groups(selectedIds: [13, 14, 15], pool: pool)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].asrIds, [13, 14, 15])
    }

    func testGroupsStaySingleWhenAdjacentSelectedIdsHaveLongSilence() {
        let pool = [
            TranscriptSegment(id: 10, text: "不乞求", startMs: 23860, endMs: 25460, videoFile: "a.MOV"),
            TranscriptSegment(id: 11, text: "不勾丝", startMs: 28600, endMs: 29980, videoFile: "a.MOV"),
            TranscriptSegment(id: 12, text: "高腰", startMs: 33820, endMs: 35200, videoFile: "a.MOV"),
            TranscriptSegment(id: 13, text: "松紧", startMs: 40200, endMs: 41600, videoFile: "a.MOV"),
        ]

        let groups = AsrContiguity.groups(selectedIds: [10, 11], pool: pool)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].asrIds, [10, 11])

        let waistGroups = AsrContiguity.groups(selectedIds: [12, 13], pool: pool)
        XCTAssertEqual(waistGroups.count, 1)
        XCTAssertEqual(waistGroups[0].asrIds, [12, 13])
    }
}
