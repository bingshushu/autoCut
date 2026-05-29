"""WhisperX forced alignment backend."""

from __future__ import annotations

import logging
import os
from typing import Any

from runtime_env import configure_runtime_env
from segment_mapper import (
    AlignedToken,
    InputSegment,
    build_full_text,
    map_tokens_to_segments,
    parse_whisperx_word_segments,
)

logger = logging.getLogger(__name__)


class WhisperXAligner:
    def __init__(self) -> None:
        self._ready = False
        self._error: str | None = None
        self._align_model: Any | None = None
        self._align_metadata: Any | None = None
        self._device = "cpu"

    @property
    def ready(self) -> bool:
        return self._ready

    @property
    def error(self) -> str | None:
        return self._error

    def load(self) -> None:
        if self._ready:
            return
        try:
            configure_runtime_env()
            import torch
            import whisperx

            cache_dir = os.environ.get("HUGGINGFACE_HUB_CACHE")
            self._device = "cuda" if torch.cuda.is_available() else "cpu"
            self._align_model, self._align_metadata = whisperx.load_align_model(
                language_code="zh",
                device=self._device,
                model_dir=cache_dir,
            )
            self._ready = True
            self._error = None
            logger.info("WhisperX align model loaded on %s", self._device)
        except Exception as exc:  # noqa: BLE001
            self._ready = False
            self._error = str(exc)
            logger.exception("Failed to load WhisperX align model")

    def align(self, wav_path: str, segments: list[InputSegment]) -> list[dict[str, Any]]:
        if not self._ready or self._align_model is None or self._align_metadata is None:
            raise RuntimeError(self._error or "WhisperX align model is not ready")

        import whisperx

        full_text, _ = build_full_text(segments)
        if not full_text.strip():
            return map_tokens_to_segments(segments, [])

        audio = whisperx.load_audio(wav_path)
        transcript_segments = [
            {
                "text": segment.text.strip(),
                "start": segment.start_ms / 1000.0,
                "end": segment.end_ms / 1000.0,
            }
            for segment in segments
            if segment.text.strip()
        ]
        if not transcript_segments:
            return map_tokens_to_segments(segments, [])

        aligned = whisperx.align(
            transcript_segments,
            self._align_model,
            self._align_metadata,
            audio,
            self._device,
            return_char_alignments=False,
        )
        tokens: list[AlignedToken] = parse_whisperx_word_segments(aligned.get("segments", []))
        if not tokens:
            logger.warning("WhisperX returned no tokens; falling back to Whisper timestamps")
            return map_tokens_to_segments(segments, [])
        return map_tokens_to_segments(segments, tokens)
