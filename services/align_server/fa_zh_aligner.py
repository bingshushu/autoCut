"""FunASR fa-zh forced alignment backend."""

from __future__ import annotations

import logging
from typing import Any

from runtime_env import FUNASR_ALIGN_MODEL, FUNASR_ALIGN_REVISION, configure_runtime_env
from segment_mapper import (
    AlignedToken,
    InputSegment,
    build_full_text,
    map_tokens_to_segments,
    parse_fa_zh_result,
)

logger = logging.getLogger(__name__)


class FaZhAligner:
    def __init__(self) -> None:
        self._model: Any | None = None
        self._ready = False
        self._error: str | None = None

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
            from funasr import AutoModel

            self._model = AutoModel(
                model=FUNASR_ALIGN_MODEL,
                model_revision=FUNASR_ALIGN_REVISION,
                disable_update=True,
            )
            self._ready = True
            self._error = None
            logger.info("fa-zh model loaded")
        except Exception as exc:  # noqa: BLE001
            self._ready = False
            self._error = str(exc)
            logger.exception("Failed to load fa-zh model")

    def align(self, wav_path: str, segments: list[InputSegment]) -> list[dict[str, Any]]:
        if not self._ready or self._model is None:
            raise RuntimeError(self._error or "fa-zh model is not ready")

        from audio_utils import write_text_file

        full_text, _ = build_full_text(segments)
        if not full_text.strip():
            return map_tokens_to_segments(segments, [])

        text_path = write_text_file(full_text)
        result = self._model.generate(
            input=(wav_path, text_path),
            data_type=("sound", "text"),
        )
        tokens: list[AlignedToken] = parse_fa_zh_result(result)
        if not tokens:
            logger.warning("fa-zh returned no tokens; falling back to Whisper timestamps")
            return map_tokens_to_segments(segments, [])
        return map_tokens_to_segments(segments, tokens)
