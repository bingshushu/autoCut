"""Configure writable local cache dirs before model downloads."""

from __future__ import annotations

import os
from pathlib import Path

SERVICE_ROOT = Path(__file__).resolve().parent
DEFAULT_CACHE_ROOT = SERVICE_ROOT / ".cache"

FUNASR_ALIGN_MODEL = "iic/speech_timestamp_prediction-v1-16k-offline"
FUNASR_ALIGN_REVISION = "v2.0.4"

# 国内默认走 HF 镜像；海外可 export AUTOCUT_HF_ENDPOINT=https://huggingface.co
DEFAULT_HF_ENDPOINT = "https://hf-mirror.com"


def configure_runtime_env() -> Path:
    cache_root = Path(os.environ.get("AUTOCUT_ALIGN_CACHE", DEFAULT_CACHE_ROOT))
    modelscope_cache = cache_root / "modelscope"
    hf_home = cache_root / "huggingface"
    hf_hub_cache = hf_home / "hub"

    for path in (cache_root, modelscope_cache, hf_home, hf_hub_cache):
        path.mkdir(parents=True, exist_ok=True)

    os.environ.setdefault("AUTOCUT_ALIGN_CACHE", str(cache_root))
    os.environ.setdefault("MODELSCOPE_CACHE", str(modelscope_cache))
    os.environ.setdefault("MODELSCOPE_HOME", str(modelscope_cache))
    os.environ.setdefault("HF_HOME", str(hf_home))
    os.environ.setdefault("HUGGINGFACE_HUB_CACHE", str(hf_hub_cache))
    os.environ.setdefault("TRANSFORMERS_CACHE", str(hf_hub_cache))
    os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")

    hf_endpoint = os.environ.get("AUTOCUT_HF_ENDPOINT") or os.environ.get("HF_ENDPOINT")
    if not hf_endpoint:
        hf_endpoint = DEFAULT_HF_ENDPOINT
    os.environ["HF_ENDPOINT"] = hf_endpoint.rstrip("/")

    # 避免 huggingface.co 不可达时长时间阻塞启动
    os.environ.setdefault("HF_HUB_HTTP_MAX_RETRIES", "2")
    os.environ.setdefault("HF_HUB_DOWNLOAD_TIMEOUT", "30")
    return cache_root


def preload_backends() -> set[str]:
    raw = os.environ.get("AUTOCUT_ALIGN_PRELOAD_BACKENDS", "fa-zh,whisperx")
    if raw.strip().lower() in {"0", "none", "off", ""}:
        return set()
    return {item.strip().lower() for item in raw.split(",") if item.strip()}
