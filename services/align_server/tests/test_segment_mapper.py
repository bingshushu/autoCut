import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from segment_mapper import (  # noqa: E402
    AlignedToken,
    InputSegment,
    clean_whisper_text,
    map_tokens_to_segments,
    parse_fa_zh_result,
)


class SegmentMapperTests(unittest.TestCase):
    def test_clean_whisper_text_strips_special_tokens(self) -> None:
        raw = "<|startoftranscript|><|zh|><|transcribe|><|0.00|>卡帕这双<|8.08|>"
        self.assertEqual(clean_whisper_text(raw), "卡帕这双")

    def test_parse_fa_zh_result_supports_spaced_char_ms_pairs(self) -> None:
        payload = {
            "text": "卡 帕 这",
            "timestamp": [[8410, 8650], [9230, 9470], [13530, 13770]],
        }
        tokens = parse_fa_zh_result([payload])
        self.assertEqual(len(tokens), 3)
        self.assertEqual(tokens[0].text, "卡")
        self.assertEqual(tokens[0].start_ms, 8410)
        self.assertEqual(tokens[0].end_ms, 8650)

    def test_parse_fa_zh_result_supports_sentence_triple_seconds(self) -> None:
        payload = {
            "timestamp": [["卡帕", 0.0, 1.2]],
        }
        tokens = parse_fa_zh_result([payload])
        self.assertEqual(len(tokens), 2)
        self.assertEqual(tokens[0].text, "卡")
        self.assertAlmostEqual(tokens[0].start_ms, 0.0)
        self.assertAlmostEqual(tokens[1].end_ms, 1200.0)

    def test_map_tokens_to_segments_updates_boundaries(self) -> None:
        segments = [
            InputSegment(text="第一句", start_ms=14000, end_ms=15400),
            InputSegment(text="第二句", start_ms=15760, end_ms=16980),
        ]
        tokens = [
            AlignedToken(text="第", start_ms=14100, end_ms=14150),
            AlignedToken(text="一", start_ms=14150, end_ms=14200),
            AlignedToken(text="句", start_ms=14200, end_ms=14300),
            AlignedToken(text="第", start_ms=15800, end_ms=15850),
            AlignedToken(text="二", start_ms=15850, end_ms=15900),
            AlignedToken(text="句", start_ms=15900, end_ms=16000),
        ]

        mapped = map_tokens_to_segments(segments, tokens)

        self.assertEqual(len(mapped), 2)
        self.assertEqual(mapped[0]["startMs"], 14100)
        self.assertEqual(mapped[0]["endMs"], 14300)
        self.assertEqual(mapped[1]["startMs"], 15800)
        self.assertEqual(mapped[1]["endMs"], 16000)
        self.assertEqual([word["text"] for word in mapped[0]["words"]], ["第", "一", "句"])
        self.assertEqual(mapped[0]["words"][0]["startMs"], 14100)
        self.assertEqual(mapped[0]["words"][-1]["endMs"], 14300)

    def test_map_tokens_to_segments_emits_per_char_words_for_chinese(self) -> None:
        segments = [
            InputSegment(text="所以整双整双是又轻又软，", start_ms=50020, end_ms=54100),
        ]
        tokens = [
            AlignedToken(text="所", start_ms=50020, end_ms=50100),
            AlignedToken(text="以", start_ms=50100, end_ms=50180),
            AlignedToken(text="整", start_ms=52100, end_ms=52180),
            AlignedToken(text="双", start_ms=52180, end_ms=52260),
            AlignedToken(text="整", start_ms=52260, end_ms=52340),
            AlignedToken(text="双", start_ms=52340, end_ms=52420),
            AlignedToken(text="是", start_ms=52420, end_ms=52500),
            AlignedToken(text="又", start_ms=52500, end_ms=52580),
            AlignedToken(text="轻", start_ms=52580, end_ms=52660),
            AlignedToken(text="又", start_ms=52660, end_ms=52740),
            AlignedToken(text="软", start_ms=52740, end_ms=52820),
            AlignedToken(text="，", start_ms=52820, end_ms=52900),
        ]

        mapped = map_tokens_to_segments(segments, tokens)

        self.assertEqual(len(mapped), 1)
        self.assertEqual(len(mapped[0]["words"]), 12)
        self.assertEqual([word["text"] for word in mapped[0]["words"]], list("所以整双整双是又轻又软，"))
        self.assertEqual(mapped[0]["words"][2]["startMs"], 52100)
        self.assertEqual(mapped[0]["words"][2]["endMs"], 52180)

    def test_map_tokens_to_segments_falls_back_when_empty(self) -> None:
        segments = [InputSegment(text="测试", start_ms=1000, end_ms=2000)]
        mapped = map_tokens_to_segments(segments, [])
        self.assertEqual(mapped[0]["startMs"], 1000)
        self.assertEqual(mapped[0]["endMs"], 2000)

    def test_map_tokens_does_not_bleed_past_asr_sentence_end(self) -> None:
        """Regression: padded alignment must not stretch to the next sentence (~9.8s)."""
        segments = [
            InputSegment(
                text="别这个少言超可惜一个 ID 只能耗几单。",
                start_ms=130,
                end_ms=3370,
            ),
        ]
        # Fewer tokens than chars — old code repeated 9890ms for trailing chars.
        tokens = [
            AlignedToken(text="别", start_ms=1970, end_ms=2100),
            AlignedToken(text="这", start_ms=2100, end_ms=2200),
            AlignedToken(text="个", start_ms=2200, end_ms=2300),
            AlignedToken(text="单", start_ms=9890, end_ms=9890),
        ]

        mapped = map_tokens_to_segments(segments, tokens)

        self.assertLessEqual(mapped[0]["endMs"], 3620)
        self.assertLessEqual(mapped[0]["words"][-1]["endMs"], 3620)


if __name__ == "__main__":
    unittest.main()
