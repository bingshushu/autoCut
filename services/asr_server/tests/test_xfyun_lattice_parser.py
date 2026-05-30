import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from xfyun_lattice_parser import build_segments_from_order_result  # noqa: E402


SAMPLE_ORDER_RESULT = {
    "lattice2": [
        {
            "json_1best": {
                "st": {
                    "bg": "50",
                    "ed": "1840",
                    "rt": [
                        {
                            "ws": [
                                {"wb": 1, "we": 16, "cw": [{"w": "这", "wp": "n"}]},
                                {"wb": 17, "we": 36, "cw": [{"w": "是", "wp": "n"}]},
                                {"wb": 172, "we": 172, "cw": [{"w": "。", "wp": "p"}]},
                            ]
                        }
                    ],
                }
            }
        }
    ]
}


class XfyunLatticeParserTests(unittest.TestCase):
    def test_build_segments_from_order_result(self) -> None:
        segments = build_segments_from_order_result(SAMPLE_ORDER_RESULT)
        self.assertEqual(len(segments), 1)
        self.assertIn("这", segments[0]["text"])
        self.assertEqual(segments[0]["startMs"], 60.0)
        self.assertGreater(segments[0]["endMs"], segments[0]["startMs"])
        self.assertTrue(segments[0]["words"])

    def test_build_segments_from_json_string(self) -> None:
        segments = build_segments_from_order_result(json.dumps(SAMPLE_ORDER_RESULT))
        self.assertEqual(len(segments), 1)


if __name__ == "__main__":
    unittest.main()
