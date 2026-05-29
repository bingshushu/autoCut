"""AutoCut forced alignment sidecar."""

from __future__ import annotations

from runtime_env import configure_runtime_env, preload_backends

configure_runtime_env()

import logging
import os
from contextlib import asynccontextmanager
from typing import Any, Dict, List, Literal, Optional

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from audio_utils import ensure_16k_mono_wav
from fa_zh_aligner import FaZhAligner
from segment_mapper import InputSegment, build_full_text, sanitize_input_segments
from whisperx_aligner import WhisperXAligner

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("autocut.align")

PORT = int(os.environ.get("AUTOCUT_ALIGN_PORT", "9848"))
PRELOAD = os.environ.get("AUTOCUT_ALIGN_PRELOAD", "1") != "0"

fa_zh_aligner = FaZhAligner()
whisperx_aligner = WhisperXAligner()


class WordPayload(BaseModel):
    text: str
    startMs: float
    endMs: float


class SegmentPayload(BaseModel):
    text: str
    startMs: float
    endMs: float
    words: Optional[List[WordPayload]] = None


class AlignRequest(BaseModel):
    audioPath: str
    videoFile: str
    backend: Literal["fa-zh", "whisperx"] = "fa-zh"
    segments: List[SegmentPayload]


class AlignResponse(BaseModel):
    segments: List[Dict[str, Any]]
    backend: str
    fullText: Optional[str] = None


class HealthResponse(BaseModel):
    status: str
    ready: bool
    fa_zh_ready: bool = Field(alias="faZhReady")
    whisperx_ready: bool = Field(alias="whisperxReady")
    backends: List[str]
    fa_zh_error: Optional[str] = Field(default=None, alias="faZhError")
    whisperx_error: Optional[str] = Field(default=None, alias="whisperxError")

    model_config = {"populate_by_name": True}


@asynccontextmanager
async def lifespan(_: FastAPI):
    if PRELOAD:
        targets = preload_backends()
        logger.info("Preloading alignment backends: %s", ", ".join(sorted(targets)) or "(none)")
        if "fa-zh" in targets:
            fa_zh_aligner.load()
        if "whisperx" in targets:
            whisperx_aligner.load()
    yield


app = FastAPI(title="AutoCut Align Service", lifespan=lifespan)


@app.get("/health")
def health() -> Dict[str, Any]:
    backends: List[str] = []
    if fa_zh_aligner.ready:
        backends.append("fa-zh")
    if whisperx_aligner.ready:
        backends.append("whisperx")

    ready = bool(backends)
    status = "ready" if ready else "loading"
    if fa_zh_aligner.error and whisperx_aligner.error:
        status = f"error: fa-zh={fa_zh_aligner.error}; whisperx={whisperx_aligner.error}"

    return {
        "status": status,
        "ready": ready,
        "faZhReady": fa_zh_aligner.ready,
        "whisperxReady": whisperx_aligner.ready,
        "backends": backends,
        "faZhError": fa_zh_aligner.error,
        "whisperxError": whisperx_aligner.error,
        "hfEndpoint": os.environ.get("HF_ENDPOINT"),
    }


@app.post("/align")
def align(request: AlignRequest) -> AlignResponse:
    if not request.segments:
        raise HTTPException(status_code=400, detail="segments must not be empty")

    if request.backend == "fa-zh":
        if not fa_zh_aligner.ready:
            fa_zh_aligner.load()
        if not fa_zh_aligner.ready:
            raise HTTPException(status_code=503, detail=fa_zh_aligner.error or "fa-zh unavailable")
        aligner = fa_zh_aligner
    else:
        if not whisperx_aligner.ready:
            whisperx_aligner.load()
        if not whisperx_aligner.ready:
            raise HTTPException(status_code=503, detail=whisperx_aligner.error or "whisperx unavailable")
        aligner = whisperx_aligner

    try:
        wav_path = ensure_16k_mono_wav(request.audioPath)
        input_segments = sanitize_input_segments(
            [
                InputSegment(
                    text=segment.text,
                    start_ms=segment.startMs,
                    end_ms=segment.endMs,
                    words=[word.model_dump() for word in (segment.words or [])],
                )
                for segment in request.segments
            ]
        )
        aligned_segments = aligner.align(wav_path, input_segments)
        full_text, _ = build_full_text(input_segments)
        return AlignResponse(
            segments=aligned_segments,
            backend=request.backend,
            fullText=full_text,
        )
    except FileNotFoundError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("Alignment failed")
        raise HTTPException(status_code=500, detail=str(exc)) from exc


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("main:app", host="127.0.0.1", port=PORT, reload=False)
