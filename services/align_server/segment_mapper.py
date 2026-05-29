"""Map character/word-level alignment back onto Whisper segment structure."""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Any

WHISPER_SPECIAL_TOKEN_RE = re.compile(r"<\|[^|]+\|>")


@dataclass
class InputSegment:
    text: str
    start_ms: float
    end_ms: float
    words: list[dict[str, Any]] | None = None


@dataclass
class AlignedToken:
    text: str
    start_ms: float
    end_ms: float


def clean_whisper_text(text: str) -> str:
    """Remove Whisper large-v3 special tokens such as <|0.00|>."""
    return WHISPER_SPECIAL_TOKEN_RE.sub("", text).strip()


def sanitize_input_segment(segment: InputSegment) -> InputSegment:
    cleaned = clean_whisper_text(segment.text)
    words = segment.words
    if words:
        words = [
            {
                **word,
                "text": clean_whisper_text(str(word.get("text", ""))),
            }
            for word in words
            if clean_whisper_text(str(word.get("text", "")))
        ]
    return InputSegment(
        text=cleaned,
        start_ms=segment.start_ms,
        end_ms=segment.end_ms,
        words=words or None,
    )


def sanitize_input_segments(segments: list[InputSegment]) -> list[InputSegment]:
    return [sanitize_input_segment(segment) for segment in segments]


def normalize_text(text: str) -> str:
    return "".join(clean_whisper_text(text).split())


def build_full_text(segments: list[InputSegment]) -> tuple[str, list[tuple[int, int]]]:
    """Return concatenated text and (start, end) char spans per segment."""
    parts: list[str] = []
    spans: list[tuple[int, int]] = []
    cursor = 0
    for segment in segments:
        normalized = normalize_text(segment.text)
        start = cursor
        parts.append(normalized)
        cursor += len(normalized)
        spans.append((start, cursor))
    return "".join(parts), spans


def map_tokens_to_segments(
    segments: list[InputSegment],
    tokens: list[AlignedToken],
) -> list[dict[str, Any]]:
    if not segments:
        return []

    full_text, spans = build_full_text(segments)
    if not full_text:
        return [_segment_to_dict(segment) for segment in segments]

    token_text = normalize_text("".join(token.text for token in tokens))
    if not token_text:
        return [_segment_to_dict(segment) for segment in segments]

    # Align token stream to full_text by sequential character matching.
    token_char_times: list[tuple[float, float]] = []
    token_index = 0
    for token in tokens:
        normalized = normalize_text(token.text)
        if not normalized:
            continue
        for _ in normalized:
            if token_index >= len(full_text):
                break
            token_char_times.append((token.start_ms, token.end_ms))
            token_index += 1

    if len(token_char_times) < len(full_text):
        if token_char_times:
            cap_end_ms = max(segment.end_ms for segment in segments)
            token_char_times = _pad_char_times(token_char_times, len(full_text), cap_end_ms)
        else:
            return [_segment_to_dict(segment) for segment in segments]

    output: list[dict[str, Any]] = []
    for segment, (span_start, span_end) in zip(segments, spans):
        if span_start >= span_end:
            output.append(_segment_to_dict(segment))
            continue

        char_times = token_char_times[span_start:span_end]
        if not char_times:
            output.append(_segment_to_dict(segment))
            continue

        start_ms = char_times[0][0]
        end_ms = char_times[-1][1]
        if end_ms <= start_ms:
            output.append(_segment_to_dict(segment))
            continue

        words = _group_words(clean_whisper_text(segment.text), char_times)
        mapped = {
            "text": clean_whisper_text(segment.text),
            "startMs": start_ms,
            "endMs": end_ms,
            "words": words,
        }
        output.append(clamp_segment_dict(mapped, segment))
    return output


def _pad_char_times(
    char_times: list[tuple[float, float]],
    target_len: int,
    cap_end_ms: float,
) -> list[tuple[float, float]]:
    """Fill missing char slots by interpolating toward ASR segment end (not repeating last token)."""
    if len(char_times) >= target_len:
        return char_times[:target_len]
    if not char_times:
        return char_times

    last_start, last_end = char_times[-1]
    pad_end = max(last_end, min(cap_end_ms, last_end + 80 * (target_len - len(char_times))))
    missing = target_len - len(char_times)
    for index in range(1, missing + 1):
        start = last_end + (pad_end - last_end) * (index - 1) / missing
        end = last_end + (pad_end - last_end) * index / missing
        char_times.append((start, max(end, start + 30)))
    return char_times


def clamp_segment_dict(
    mapped: dict[str, Any],
    original: InputSegment,
    *,
    end_slack_ms: float = 250,
) -> dict[str, Any]:
    """Keep aligned times near Paraformer sentence boundaries to avoid cross-sentence bleed."""
    orig_start = float(original.start_ms)
    orig_end = float(original.end_ms)
    if orig_end <= orig_start:
        return mapped

    start = float(mapped["startMs"])
    end = float(mapped["endMs"])
    max_end = orig_end + end_slack_ms
    min_start = max(0.0, orig_start - end_slack_ms)

    start = max(min_start, min(start, orig_end))
    end = max(start + 50, min(end, max_end))

    words = _clamp_words(mapped.get("words") or [], start, end)
    if words:
        start = float(words[0]["startMs"])
        end = float(words[-1]["endMs"])

    return {
        **mapped,
        "startMs": start,
        "endMs": end,
        "words": words,
    }


def _clamp_words(
    words: list[dict[str, Any]],
    seg_start: float,
    seg_end: float,
) -> list[dict[str, Any]]:
    clamped: list[dict[str, Any]] = []
    for word in words:
        start = max(seg_start, min(float(word["startMs"]), seg_end))
        end = max(start + 30, min(float(word["endMs"]), seg_end))
        if clamped and start < float(clamped[-1]["endMs"]):
            start = float(clamped[-1]["endMs"])
        end = max(end, start + 30)
        end = min(end, seg_end)
        clamped.append({**word, "startMs": start, "endMs": end})
    return clamped


def _display_chars(text: str) -> list[str]:
    """Visible characters in display order, excluding whitespace."""
    return [char for char in text if not char.isspace()]


def _uses_spaced_words(text: str) -> bool:
    return any(char.isspace() for char in text)


def _group_words(
    original_text: str,
    char_times: list[tuple[float, float]],
) -> list[dict[str, Any]]:
    raw_words = [word for word in original_text.split() if word]
    if raw_words and _uses_spaced_words(original_text):
        return _group_spaced_words(original_text, char_times, raw_words)

    words: list[dict[str, Any]] = []
    for index, char in enumerate(_display_chars(original_text)):
        if index >= len(char_times):
            break
        start_ms, end_ms = char_times[index]
        words.append(
            {
                "text": char,
                "startMs": start_ms,
                "endMs": end_ms,
            }
        )
    return words


def _group_spaced_words(
    original_text: str,
    char_times: list[tuple[float, float]],
    raw_words: list[str],
) -> list[dict[str, Any]]:
    """Space-delimited text (e.g. English): one word entry per token."""
    words: list[dict[str, Any]] = []
    cursor = 0
    for raw_word in raw_words:
        normalized = normalize_text(raw_word)
        if not normalized:
            continue
        end = cursor + len(normalized)
        slice_times = char_times[cursor:end]
        if not slice_times:
            cursor = end
            continue
        words.append(
            {
                "text": raw_word,
                "startMs": slice_times[0][0],
                "endMs": slice_times[-1][1],
            }
        )
        cursor = end
    return words


def _segment_to_dict(segment: InputSegment) -> dict[str, Any]:
    return {
        "text": clean_whisper_text(segment.text),
        "startMs": segment.start_ms,
        "endMs": segment.end_ms,
        "words": segment.words or [],
    }


def _timestamp_values_are_milliseconds(pairs: list[Any]) -> bool:
    values: list[float] = []
    for pair in pairs[: min(len(pairs), 8)]:
        if not isinstance(pair, (list, tuple)) or len(pair) < 2:
            continue
        values.extend([float(pair[0]), float(pair[1])])
    if not values:
        return True
    return max(values) > 100


def parse_fa_zh_result(result: Any) -> list[AlignedToken]:
    tokens: list[AlignedToken] = []
    if not result:
        return tokens

    payload = result[0] if isinstance(result, list) else result
    if isinstance(payload, dict):
        text = payload.get("text") or ""
        stamp_sents = payload.get("timestamp") or payload.get("timestamps") or []

        if isinstance(stamp_sents, list) and stamp_sents:
            first = stamp_sents[0]
            # FunASR offline: "卡 帕 这 双" + [[8410, 8650], ...] (milliseconds)
            if (
                text
                and isinstance(first, (list, tuple))
                and len(first) == 2
            ):
                chars = [part for part in text.split() if part]
                use_ms = _timestamp_values_are_milliseconds(stamp_sents)
                for idx, char in enumerate(chars):
                    if idx >= len(stamp_sents):
                        break
                    pair = stamp_sents[idx]
                    if not isinstance(pair, (list, tuple)) or len(pair) < 2:
                        continue
                    start = float(pair[0])
                    end = float(pair[1])
                    if not use_ms:
                        start *= 1000
                        end *= 1000
                    tokens.append(
                        AlignedToken(
                            text=char,
                            start_ms=start,
                            end_ms=end,
                        )
                    )
                return tokens

            # Legacy sentence triples: [text, start_sec, end_sec]
            for item in stamp_sents:
                if not isinstance(item, (list, tuple)) or len(item) < 3:
                    continue
                token_text, start, end = item[0], float(item[1]), float(item[2])
                tokens.extend(_split_token(str(token_text), start * 1000, end * 1000))
            if tokens:
                return tokens

        starts = payload.get("start") or []
        ends = payload.get("end") or []
        if isinstance(starts, list) and isinstance(ends, list) and text:
            chars = list(normalize_text(text))
            for idx, char in enumerate(chars):
                if idx >= len(starts) or idx >= len(ends):
                    break
                tokens.append(
                    AlignedToken(
                        text=char,
                        start_ms=float(starts[idx]) * 1000,
                        end_ms=float(ends[idx]) * 1000,
                    )
                )
            return tokens

    if isinstance(payload, str):
        return tokens

    return tokens


def parse_whisperx_word_segments(segments: list[dict[str, Any]]) -> list[AlignedToken]:
    tokens: list[AlignedToken] = []
    for segment in segments:
        for word in segment.get("words") or []:
            text = (word.get("word") or word.get("text") or "").strip()
            if not text:
                continue
            start = word.get("start")
            end = word.get("end")
            if start is None or end is None:
                continue
            tokens.extend(_split_token(text, float(start) * 1000, float(end) * 1000))
    return tokens


def _split_token(text: str, start_ms: float, end_ms: float) -> list[AlignedToken]:
    chars = list(normalize_text(text))
    if not chars:
        return []
    if len(chars) == 1:
        return [AlignedToken(text=chars[0], start_ms=start_ms, end_ms=end_ms)]

    duration = max(end_ms - start_ms, 1.0)
    step = duration / len(chars)
    tokens: list[AlignedToken] = []
    for index, char in enumerate(chars):
        char_start = start_ms + step * index
        char_end = start_ms + step * (index + 1)
        tokens.append(AlignedToken(text=char, start_ms=char_start, end_ms=char_end))
    return tokens
