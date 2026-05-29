import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from segment_builder import build_segments_from_sentence_info  # noqa: E402


class SegmentBuilderTests(unittest.TestCase):
    def test_build_segments_from_sentence_info(self) -> None:
        sentence_info = [
            {
                "text": "卡帕这双爆火的鎏金跑鞋终于是补货了，",
                "start": 900,
                "end": 8200,
                "timestamp": [[900, 1080], [1080, 1260]],
            }
        ]
        segments = build_segments_from_sentence_info(sentence_info)
        self.assertEqual(len(segments), 1)
        self.assertEqual(segments[0]["startMs"], 900)
        self.assertEqual(segments[0]["endMs"], 8200)
        self.assertIn("卡帕", segments[0]["text"])


if __name__ == "__main__":
    unittest.main()
