"""FunASR Paraformer-zh ASR backend."""

from __future__ import annotations

import logging
from typing import Any

from runtime_env import (
    PARAFORMER_MODEL,
    PARAFORMER_REVISION,
    PUNC_MODEL,
    PUNC_REVISION,
    VAD_MODEL,
    VAD_REVISION,
    configure_runtime_env,
)
from segment_builder import build_segments_from_sentence_info

logger = logging.getLogger(__name__)


class ParaformerEngine:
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

    @property
    def model_name(self) -> str:
        return PARAFORMER_MODEL

    def load(self) -> None:
        if self._ready:
            return
        try:
            configure_runtime_env()
            from funasr import AutoModel

            self._model = AutoModel(
                model=PARAFORMER_MODEL,
                model_revision=PARAFORMER_REVISION,
                vad_model=VAD_MODEL,
                vad_model_revision=VAD_REVISION,
                punc_model=PUNC_MODEL,
                punc_model_revision=PUNC_REVISION,
                disable_update=True,
            )
            self._ready = True
            self._error = None
            logger.info("Paraformer-zh model loaded")
        except Exception as exc:  # noqa: BLE001
            self._ready = False
            self._error = str(exc)
            logger.exception("Failed to load Paraformer-zh model")

    def transcribe(self, audio_path: str, video_file: str, language: str = "zh") -> dict[str, Any]:
        if not self._ready or self._model is None:
            raise RuntimeError(self._error or "Paraformer model is not ready")

        del language  # Paraformer-zh is Chinese-first; kept for API compatibility.

        results = self._model.generate(
            input=audio_path,
            batch_size_s=300,
            sentence_timestamp=True,
        )
        if not results:
            raise RuntimeError("Paraformer returned empty result")

        payload = results[0]
        sentence_info = payload.get("sentence_info") or []
        segments = build_segments_from_sentence_info(sentence_info)
        if not segments:
            raise RuntimeError("Paraformer produced no sentence segments")

        full_text = str(payload.get("text", "")).strip()
        if not full_text:
            full_text = "".join(str(item.get("text", "")) for item in sentence_info)

        return {
            "segments": segments,
            "fullText": full_text,
            "engine": "paraformer",
            "paraformerRaw": {
                "videoFile": video_file,
                "audioPath": audio_path,
                "modelName": PARAFORMER_MODEL,
                "text": full_text,
                "sentenceInfo": sentence_info,
            },
        }
