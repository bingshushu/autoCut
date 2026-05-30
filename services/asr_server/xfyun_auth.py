"""Xfyun iFlytek ASR request signing helpers."""

from __future__ import annotations

import base64
import hashlib
import hmac
import time
from datetime import datetime, timezone, timedelta
from urllib.parse import quote


def standard_signa(app_id: str, secret_key: str, ts: int | None = None) -> tuple[int, str]:
    """录音文件转写标准版 signa = Base64(HmacSHA1(MD5(appId+ts), secretKey))."""
    timestamp = int(time.time()) if ts is None else ts
    base_string = f"{app_id}{timestamp}"
    md5_hex = hashlib.md5(base_string.encode("utf-8")).hexdigest()
    digest = hmac.new(
        secret_key.encode("utf-8"),
        md5_hex.encode("utf-8"),
        hashlib.sha1,
    ).digest()
    return timestamp, base64.b64encode(digest).decode("utf-8")


def llm_datetime_string(now: datetime | None = None) -> str:
    """Format: yyyy-MM-dd'T'HH:mm:ss+0800"""
    tz = timezone(timedelta(hours=8))
    dt = now or datetime.now(tz)
    return dt.strftime("%Y-%m-%dT%H:%M:%S") + "+0800"


def llm_signature(access_key_secret: str, query_params: dict[str, str]) -> str:
    """录音文件转写大模型：排序参数、URL 编码后 HmacSHA1 + Base64。"""
    items = sorted(
        (key, value)
        for key, value in query_params.items()
        if key != "signature" and value
    )
    base_string = "&".join(
        f"{key}={quote(str(value), safe='')}" for key, value in items
    )
    digest = hmac.new(
        access_key_secret.encode("utf-8"),
        base_string.encode("utf-8"),
        hashlib.sha1,
    ).digest()
    return base64.b64encode(digest).decode("utf-8")
