"""Xfyun 录音文件转写标准版 (ifasr_new / raasr)."""

from __future__ import annotations

import logging
import os
from pathlib import Path
from typing import Any
from urllib.parse import urlencode

from audio_utils import get_audio_duration_ms
from xfyun_auth import standard_signa
from xfyun_client import assert_xfyun_success, extract_order_id, http_post, poll_until_complete
from xfyun_lattice_parser import build_segments_from_order_result

logger = logging.getLogger(__name__)

DEFAULT_BASE_URL = "https://raasr.xfyun.cn"
UPLOAD_PATH = "/v2/api/upload"
RESULT_PATH = "/v2/api/getResult"


def _map_language(language: str) -> str:
    normalized = (language or "zh").strip().lower()
    if normalized in {"zh", "cn", "zh-cn", "zh_cn"}:
        return "cn"
    if normalized in {"en", "en-us", "en_us"}:
        return "en"
    return normalized or "cn"


class IfasrStandardEngine:
    engine_name = "ifasr_standard"

    def __init__(self) -> None:
        self._ready = False
        self._error: str | None = None
        self._app_id = os.environ.get("XFYUN_APP_ID", "").strip()
        self._secret_key = os.environ.get("XFYUN_SECRET_KEY", "").strip()
        self._base_url = os.environ.get("XFYUN_IFASR_STANDARD_BASE_URL", DEFAULT_BASE_URL).rstrip("/")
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
        return "xfyun-ifasr-standard"

    def load(self) -> None:
        if not self._app_id or not self._secret_key:
            self._ready = False
            self._error = "Missing XFYUN_APP_ID or XFYUN_SECRET_KEY"
            return
        self._ready = True
        self._error = None
        logger.info("Xfyun ifasr_standard credentials validated")

    def transcribe(self, audio_path: str, video_file: str, language: str = "zh") -> dict[str, Any]:
        if not self._ready:
            raise RuntimeError(self._error or "ifasr_standard is not ready")

        path = Path(audio_path)
        if not path.exists():
            raise FileNotFoundError(f"Audio file not found: {audio_path}")

        file_size = path.stat().st_size
        duration_ms = get_audio_duration_ms(str(path))
        file_name = path.name
        ts, signa = standard_signa(self._app_id, self._secret_key)

        query = urlencode(
            {
                "appId": self._app_id,
                "ts": str(ts),
                "signa": signa,
                "fileName": file_name,
                "fileSize": str(file_size),
                "duration": str(duration_ms),
                "language": _map_language(language),
            }
        )
        upload_url = f"{self._base_url}{UPLOAD_PATH}?{query}"
        audio_bytes = path.read_bytes()
        upload_payload = assert_xfyun_success(
            http_post(
                upload_url,
                body=audio_bytes,
                headers={"Content-Type": "application/octet-stream"},
            ),
            "upload",
        )
        order_id = extract_order_id(upload_payload)
        logger.info("Xfyun standard upload ok, orderId=%s", order_id)

        def fetch_result() -> dict[str, Any]:
            result_ts, result_signa = standard_signa(self._app_id, self._secret_key)
            result_query = urlencode(
                {
                    "appId": self._app_id,
                    "ts": str(result_ts),
                    "signa": result_signa,
                    "orderId": order_id,
                }
            )
            result_url = f"{self._base_url}{RESULT_PATH}?{result_query}"
            return http_post(result_url, body=b"{}", headers={"Content-Type": "application/json"})

        content = poll_until_complete(
            fetch_result,
            poll_interval=self._poll_interval,
            poll_timeout=self._poll_timeout,
        )
        segments = build_segments_from_order_result(str(content.get("orderResult") or ""))
        if not segments:
            raise RuntimeError("Xfyun ifasr_standard produced no sentence segments")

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
            },
        }
