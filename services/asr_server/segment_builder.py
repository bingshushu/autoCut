"""Convert FunASR sentence_info into AutoCut transcript segments."""

from __future__ import annotations

from typing import Any


def _normalize_chars(text: str) -> list[str]:
    return [char for char in text if not char.isspace()]


def _build_words(text: str, char_timestamps: list[list[float]]) -> list[dict[str, Any]]:
    chars = _normalize_chars(text)
    if not chars:
        return []

    if len(char_timestamps) >= len(chars):
        words: list[dict[str, Any]] = []
        for index, char in enumerate(chars):
            start_ms, end_ms = char_timestamps[index]
            words.append(
                {
                    "text": char,
                    "startMs": float(start_ms),
                    "endMs": float(end_ms),
                }
            )
        return words

    return [
        {
            "text": text.strip(),
            "startMs": float(char_timestamps[0][0]),
            "endMs": float(char_timestamps[-1][1]),
        }
    ]


def build_segments_from_sentence_info(sentence_info: list[dict[str, Any]]) -> list[dict[str, Any]]:
    segments: list[dict[str, Any]] = []
    for sentence in sentence_info:
        text = str(sentence.get("text", "")).strip()
        if not text:
            continue
        start_ms = float(sentence["start"])
        end_ms = float(sentence["end"])
        if end_ms <= start_ms:
            continue
        char_timestamps = sentence.get("timestamp") or []
        words = _build_words(text, char_timestamps)
        segments.append(
            {
                "text": text,
                "startMs": start_ms,
                "endMs": end_ms,
                "words": words,
            }
        )
    return segments
