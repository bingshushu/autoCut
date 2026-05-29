"""Configure writable local cache dirs before FunASR model downloads."""

from __future__ import annotations

import os
from pathlib import Path

SERVICE_ROOT = Path(__file__).resolve().parent
DEFAULT_CACHE_ROOT = SERVICE_ROOT / ".cache"

PARAFORMER_MODEL = "paraformer-zh"
PARAFORMER_REVISION = "v2.0.4"
VAD_MODEL = "fsmn-vad"
VAD_REVISION = "v2.0.4"
PUNC_MODEL = "ct-punc-c"
PUNC_REVISION = "v2.0.4"


def configure_runtime_env() -> Path:
    cache_root = Path(os.environ.get("AUTOCUT_ASR_CACHE", DEFAULT_CACHE_ROOT))
    modelscope_cache = cache_root / "modelscope"

    for path in (cache_root, modelscope_cache):
        path.mkdir(parents=True, exist_ok=True)

    os.environ.setdefault("AUTOCUT_ASR_CACHE", str(cache_root))
    os.environ.setdefault("MODELSCOPE_CACHE", str(modelscope_cache))
    os.environ.setdefault("MODELSCOPE_HOME", str(modelscope_cache))
    os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")
    return cache_root
