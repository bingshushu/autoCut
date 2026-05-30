"""Xfyun 录音文件转写大模型版 (Ifasr_llm)."""

from __future__ import annotations

import logging
import os
import secrets
import string
from datetime import datetime, timezone, timedelta
from pathlib import Path
from typing import Any
from urllib.parse import urlencode

from audio_utils import get_audio_duration_ms
from xfyun_auth import llm_datetime_string, llm_signature
from xfyun_client import assert_xfyun_success, extract_order_id, http_post, poll_until_complete
from xfyun_lattice_parser import build_segments_from_order_result

logger = logging.getLogger(__name__)

DEFAULT_BASE_URL = "https://office-api-ist-dx.iflyaisol.com"
UPLOAD_PATH = "/v2/upload"
RESULT_PATH = "/v2/getResult"


def _random_signature_token() -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(16))


def _map_language(language: str) -> str:
    configured = os.environ.get("XFYUN_IFASR_LLM_LANGUAGE", "").strip()
    if configured:
        return configured
    normalized = (language or "zh").strip().lower()
    if normalized in {"minor", "autominor"}:
        return "autominor"
    return "autodialect"


class IfasrLlmEngine:
    engine_name = "ifasr_llm"

    def __init__(self) -> None:
        self._ready = False
        self._error: str | None = None
        self._app_id = os.environ.get("XFYUN_APP_ID", "").strip()
        self._access_key_id = os.environ.get("XFYUN_ACCESS_KEY_ID", "").strip()
        self._access_key_secret = os.environ.get("XFYUN_ACCESS_KEY_SECRET", "").strip()
        self._base_url = os.environ.get("XFYUN_IFASR_LLM_BASE_URL", DEFAULT_BASE_URL).rstrip("/")
        self._poll_interval = float(os.environ.get("XFYUN_IFASR_POLL_INTERVAL", "3"))
        self._poll_timeout = float(os.environ.get("XFYUN_IFASR_POLL_TIMEOUT", "3600"))

    @property
    def ready(self) -> bool:
        return self._ready

    @property
    def error(self) -> str | None:
        return self._error

    @property
    def model_name(self) -> str:
        return "xfyun-ifasr-llm"

    def load(self) -> None:
        missing = []
        if not self._app_id:
            missing.append("XFYUN_APP_ID")
        if not self._access_key_id:
            missing.append("XFYUN_ACCESS_KEY_ID")
        if not self._access_key_secret:
            missing.append("XFYUN_ACCESS_KEY_SECRET")
        if missing:
            self._ready = False
            self._error = f"Missing {', '.join(missing)}"
            return
        self._ready = True
        self._error = None
        logger.info("Xfyun ifasr_llm credentials validated")

    def _signed_upload_params(
        self,
        *,
        file_name: str,
        file_size: int,
        duration_ms: int,
        language: str,
        signature_random: str,
    ) -> tuple[dict[str, str], str]:
        params = {
            "appId": self._app_id,
            "accessKeyId": self._access_key_id,
            "dateTime": llm_datetime_string(datetime.now(timezone(timedelta(hours=8)))),
            "signatureRandom": signature_random,
            "fileSize": str(file_size),
            "fileName": file_name,
            "language": language,
            "duration": str(duration_ms),
        }
        signature = llm_signature(self._access_key_secret, params)
        return params, signature

    def transcribe(self, audio_path: str, video_file: str, language: str = "zh") -> dict[str, Any]:
        if not self._ready:
            raise RuntimeError(self._error or "ifasr_llm is not ready")

        path = Path(audio_path)
        if not path.exists():
            raise FileNotFoundError(f"Audio file not found: {audio_path}")

        file_size = path.stat().st_size
        duration_ms = get_audio_duration_ms(str(path))
        file_name = path.name
        mapped_language = _map_language(language)
        signature_random = _random_signature_token()

        upload_params, upload_signature = self._signed_upload_params(
            file_name=file_name,
            file_size=file_size,
            duration_ms=duration_ms,
            language=mapped_language,
            signature_random=signature_random,
        )
        upload_url = f"{self._base_url}{UPLOAD_PATH}?{urlencode(upload_params)}"
        audio_bytes = path.read_bytes()
        upload_payload = assert_xfyun_success(
            http_post(
                upload_url,
                body=audio_bytes,
                headers={
                    "Content-Type": "application/octet-stream",
                    "signature": upload_signature,
                },
            ),
            "upload",
        )
        order_id = extract_order_id(upload_payload)
        logger.info("Xfyun llm upload ok, orderId=%s", order_id)

        def fetch_result() -> dict[str, Any]:
            result_params = {
                "appId": self._app_id,
                "accessKeyId": self._access_key_id,
                "dateTime": llm_datetime_string(datetime.now(timezone(timedelta(hours=8)))),
                "signatureRandom": signature_random,
                "orderId": order_id,
                "resultType": "transfer",
            }
            result_signature = llm_signature(self._access_key_secret, result_params)
            result_url = f"{self._base_url}{RESULT_PATH}?{urlencode(result_params)}"
            return http_post(
                result_url,
                body=b"{}",
                headers={
                    "Content-Type": "application/json",
                    "signature": result_signature,
                },
            )

        content = poll_until_complete(
            fetch_result,
            poll_interval=self._poll_interval,
            poll_timeout=self._poll_timeout,
        )
        segments = build_segments_from_order_result(str(content.get("orderResult") or ""))
        if not segments:
            raise RuntimeError("Xfyun ifasr_llm produced no sentence segments")

        full_text = "".join(str(item["text"]) for item in segments)
        return {
            "segments": segments,
            "fullText": full_text,
            "engine": self.engine_name,
            "paraformerRaw": None,
            "xfyunRaw": {
                "videoFile": video_file,
                "audioPath": audio_path,
                "orderId": order_id,
                "orderInfo": content.get("orderInfo"),
                "language": mapped_language,
            },
        }
