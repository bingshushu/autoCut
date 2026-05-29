"""AutoCut Paraformer-zh ASR sidecar."""

from __future__ import annotations

import logging
import os
from contextlib import asynccontextmanager
from typing import Any, Dict, List, Optional

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from audio_utils import ensure_16k_mono_wav
from paraformer_engine import ParaformerEngine
from runtime_env import configure_runtime_env

configure_runtime_env()

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("autocut.asr")

PORT = int(os.environ.get("AUTOCUT_ASR_PORT", "9849"))
PRELOAD = os.environ.get("AUTOCUT_ASR_PRELOAD", "1") != "0"

engine = ParaformerEngine()


class WordPayload(BaseModel):
    text: str
    startMs: float
    endMs: float


class SegmentPayload(BaseModel):
    text: str
    startMs: float
    endMs: float
    words: Optional[List[WordPayload]] = None


class TranscribeRequest(BaseModel):
    audioPath: str
    videoFile: str
    language: Optional[str] = "zh"


class TranscribeResponse(BaseModel):
    segments: List[SegmentPayload]
    fullText: Optional[str] = None
    engine: Optional[str] = "paraformer"
    paraformerRaw: Optional[Dict[str, Any]] = None


class HealthResponse(BaseModel):
    status: str
    model: str
    ready: bool
    engine: str = "paraformer"


@asynccontextmanager
async def lifespan(_: FastAPI):
    if PRELOAD:
        logger.info("Preloading Paraformer-zh…")
        engine.load()
    yield


app = FastAPI(title="AutoCut ASR Service", lifespan=lifespan)


@app.get("/health")
def health() -> HealthResponse:
    if engine.ready:
        return HealthResponse(status="ready", model=engine.model_name, ready=True)
    if engine.error:
        return HealthResponse(status=f"error: {engine.error}", model=engine.model_name, ready=False)
    return HealthResponse(status="starting", model=engine.model_name, ready=False)


@app.post("/transcribe")
def transcribe(request: TranscribeRequest) -> TranscribeResponse:
    if not engine.ready:
        engine.load()
    if not engine.ready:
        raise HTTPException(status_code=503, detail=engine.error or "Paraformer unavailable")

    try:
        wav_path = ensure_16k_mono_wav(request.audioPath)
        payload = engine.transcribe(
            audio_path=wav_path,
            video_file=request.videoFile,
            language=request.language or "zh",
        )
        return TranscribeResponse(**payload)
    except FileNotFoundError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("ASR failed")
        raise HTTPException(status_code=500, detail=str(exc)) from exc


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("main:app", host="127.0.0.1", port=PORT, reload=False)
