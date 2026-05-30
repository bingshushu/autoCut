import AutoCutCore
import XCTest

final class XfyunLatticeParserTests: XCTestCase {
    func testBuildSegmentsFromLattice2() throws {
        let json = """
        {
          "lattice2": [
            {
              "json_1best": {
                "st": {
                  "bg": "50",
                  "ed": "1840",
                  "rt": [
                    {
                      "ws": [
                        { "wb": 1, "we": 16, "cw": [{ "w": "这", "wp": "n" }] },
                        { "wb": 17, "we": 36, "cw": [{ "w": "是", "wp": "n" }] },
                        { "wb": 172, "we": 172, "cw": [{ "w": "。", "wp": "p" }] }
                      ]
                    }
                  ]
                }
              }
            }
          ]
        }
        """
        let segments = try XfyunLatticeParser.buildSegments(from: json)
        XCTAssertEqual(segments.count, 1)
        XCTAssertTrue(segments[0].text.contains("这"))
        XCTAssertGreaterThan(segments[0].endMs, segments[0].startMs)
        XCTAssertFalse(segments[0].words?.isEmpty ?? true)
    }
}
