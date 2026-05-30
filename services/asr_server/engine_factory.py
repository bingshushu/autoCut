"""Select ASR backend from AUTOCUT_ASR_ENGINE."""

from __future__ import annotations

import os
from typing import Any, Protocol

from ifasr_llm_engine import IfasrLlmEngine
from ifasr_standard_engine import IfasrStandardEngine
from paraformer_engine import ParaformerEngine


class AsrEngine(Protocol):
    @property
    def ready(self) -> bool: ...

    @property
    def error(self) -> str | None: ...

    @property
    def model_name(self) -> str: ...

    def load(self) -> None: ...

    def transcribe(self, audio_path: str, video_file: str, language: str = "zh") -> dict[str, Any]: ...


_ALIASES = {
    "paraformer": "paraformer",
    "ifasr_standard": "ifasr_standard",
    "xfyun_standard": "ifasr_standard",
    "ifasr_new": "ifasr_standard",
    "ifasr_llm": "ifasr_llm",
    "xfyun_llm": "ifasr_llm",
}


def resolve_engine_name(raw: str | None = None) -> str:
    value = (raw or os.environ.get("AUTOCUT_ASR_ENGINE", "paraformer")).strip().lower()
    return _ALIASES.get(value, value)


def create_engine(name: str | None = None) -> AsrEngine:
    engine_name = resolve_engine_name(name)
    if engine_name == "paraformer":
        return ParaformerEngine()
    if engine_name == "ifasr_standard":
        return IfasrStandardEngine()
    if engine_name == "ifasr_llm":
        return IfasrLlmEngine()
    raise ValueError(
        f"Unknown AUTOCUT_ASR_ENGINE={engine_name!r}. "
        "Use paraformer, ifasr_standard, or ifasr_llm."
    )
