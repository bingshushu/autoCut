"""Shared HTTP helpers for Xfyun file ASR APIs."""

from __future__ import annotations

import json
import logging
import time
import urllib.error
import urllib.request
from typing import Any, Callable

logger = logging.getLogger(__name__)


def http_post(
    url: str,
    body: bytes | None = None,
    headers: dict[str, str] | None = None,
    timeout: float = 300,
) -> dict[str, Any]:
    request = urllib.request.Request(
        url=url,
        data=body,
        method="POST",
        headers=headers or {},
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            payload = response.read().decode("utf-8")
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code} from Xfyun: {detail}") from exc
    except urllib.error.URLError as exc:
        raise RuntimeError(f"Network error calling Xfyun: {exc}") from exc

    try:
        data = json.loads(payload)
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"Invalid JSON from Xfyun: {payload[:500]}") from exc
    if not isinstance(data, dict):
        raise RuntimeError(f"Unexpected Xfyun response: {payload[:500]}")
    return data


def assert_xfyun_success(payload: dict[str, Any], action: str) -> dict[str, Any]:
    code = str(payload.get("code", ""))
    if code != "000000":
        desc = payload.get("descInfo") or payload.get("desc") or payload
        raise RuntimeError(f"Xfyun {action} failed ({code}): {desc}")
    return payload


def extract_order_id(payload: dict[str, Any]) -> str:
    content = payload.get("content")
    if isinstance(content, dict):
        order_id = content.get("orderId")
        if order_id:
            return str(order_id)
    order_id = payload.get("orderId")
    if order_id:
        return str(order_id)
    raise RuntimeError(f"Xfyun upload response missing orderId: {payload}")


def poll_until_complete(
    fetch_result: Callable[[], dict[str, Any]],
    *,
    poll_interval: float,
    poll_timeout: float,
) -> dict[str, Any]:
    deadline = time.time() + poll_timeout
    sleep_seconds = poll_interval

    while time.time() < deadline:
        payload = assert_xfyun_success(fetch_result(), "getResult")
        content = payload.get("content")
        if not isinstance(content, dict):
            raise RuntimeError(f"Xfyun getResult missing content: {payload}")

        order_info = content.get("orderInfo") or {}
        status = int(order_info.get("status", -999))
        if status == 4:
            order_result = content.get("orderResult") or ""
            if not str(order_result).strip():
                raise RuntimeError("Xfyun order completed but orderResult is empty")
            return content
        if status == -1:
            fail_type = order_info.get("failType", "?")
            raise RuntimeError(f"Xfyun order failed (failType={fail_type})")

        estimate_ms = content.get("taskEstimateTime")
        if isinstance(estimate_ms, (int, float)) and estimate_ms > 0:
            sleep_seconds = max(poll_interval, float(estimate_ms) / 1000 / 2)
        else:
            sleep_seconds = poll_interval

        logger.info("Xfyun order status=%s, polling again in %.1fs", status, sleep_seconds)
        time.sleep(min(sleep_seconds, 30))

    raise TimeoutError(f"Xfyun ASR polling timed out after {poll_timeout:.0f}s")
