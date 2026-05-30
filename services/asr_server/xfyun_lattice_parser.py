"""Parse Xfyun orderResult lattice JSON into AutoCut transcript segments."""

from __future__ import annotations

import json
import re
from typing import Any


def _parse_st_payload(json_1best: Any) -> dict[str, Any] | None:
    if json_1best is None:
        return None
    if isinstance(json_1best, str):
        try:
            payload = json.loads(json_1best)
        except json.JSONDecodeError:
            return None
        return payload.get("st") if isinstance(payload, dict) else None
    if isinstance(json_1best, dict):
        st = json_1best.get("st")
        return st if isinstance(st, dict) else json_1best
    return None


def _collect_ws_items(st: dict[str, Any]) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    for rt in st.get("rt") or []:
        if not isinstance(rt, dict):
            continue
        for ws in rt.get("ws") or []:
            if isinstance(ws, dict):
                items.append(ws)
    return items


def _word_text(cw: dict[str, Any]) -> str:
    text = str(cw.get("w") or "")
    wp = str(cw.get("wp") or "n")
    if wp == "g" or not text:
        return ""
    return text


def _extract_sentence_text(st: dict[str, Any]) -> str:
    parts: list[str] = []
    for ws in _collect_ws_items(st):
        for cw in ws.get("cw") or []:
            if not isinstance(cw, dict):
                continue
            text = _word_text(cw)
            if text:
                parts.append(text)
    text = "".join(parts)
    return re.sub(r"\s+", "", text).strip()


def _extract_words(st: dict[str, Any], sentence_start_ms: int) -> list[dict[str, float | str]]:
    words: list[dict[str, float | str]] = []
    for ws in _collect_ws_items(st):
        wb = int(ws.get("wb") or 0)
        we = int(ws.get("we") or wb)
        for cw in ws.get("cw") or []:
            if not isinstance(cw, dict):
                continue
            text = _word_text(cw)
            if not text:
                continue
            start_ms = float(sentence_start_ms + wb * 10)
            end_ms = float(max(sentence_start_ms + we * 10, start_ms + 30))
            words.append({"text": text, "startMs": start_ms, "endMs": end_ms})
    return words


def build_segments_from_order_result(order_result: str | dict[str, Any]) -> list[dict[str, Any]]:
    if isinstance(order_result, str):
        if not order_result.strip():
            return []
        payload = json.loads(order_result)
    else:
        payload = order_result

    lattice = payload.get("lattice2") or payload.get("lattice") or []
    segments: list[dict[str, Any]] = []

    for item in lattice:
        if not isinstance(item, dict):
            continue
        st = _parse_st_payload(item.get("json_1best"))
        if not st:
            continue

        start_ms = float(st.get("bg") or 0)
        end_ms = float(st.get("ed") or 0)
        text = _extract_sentence_text(st)
        if not text or end_ms <= start_ms:
            continue

        words = _extract_words(st, int(start_ms))
        if words:
            start_ms = float(words[0]["startMs"])
            end_ms = float(words[-1]["endMs"])

        segments.append(
            {
                "text": text,
                "startMs": start_ms,
                "endMs": end_ms,
                "words": words,
            }
        )

    return segments
