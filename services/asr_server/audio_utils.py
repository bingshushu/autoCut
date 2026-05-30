"""Audio conversion helpers for ASR sidecar."""

from __future__ import annotations

import shutil
import subprocess
import tempfile
from pathlib import Path


def ensure_16k_mono_wav(audio_path: str) -> str:
    source = Path(audio_path)
    if not source.exists():
        raise FileNotFoundError(f"Audio file not found: {audio_path}")

    if source.suffix.lower() == ".wav":
        return str(source)

    if shutil.which("ffmpeg") is None:
        raise RuntimeError("ffmpeg is required to convert audio for ASR")

    temp_dir = Path(tempfile.gettempdir()) / "autocut_asr"
    temp_dir.mkdir(parents=True, exist_ok=True)
    target = temp_dir / f"{source.stem}_{source.stat().st_mtime_ns}.16k.wav"

    command = [
        "ffmpeg",
        "-y",
        "-i",
        str(source),
        "-ac",
        "1",
        "-ar",
        "16000",
        str(target),
    ]
    completed = subprocess.run(
        command,
        capture_output=True,
        text=True,
        check=False,
    )
    if completed.returncode != 0:
        stderr = completed.stderr.strip() or completed.stdout.strip()
        raise RuntimeError(f"ffmpeg failed: {stderr}")
    return str(target)


def get_audio_duration_ms(audio_path: str) -> int:
    """Return media duration in milliseconds via ffprobe."""
    if shutil.which("ffprobe") is None:
        raise RuntimeError("ffprobe is required for cloud ASR upload metadata")

    command = [
        "ffprobe",
        "-v",
        "error",
        "-show_entries",
        "format=duration",
        "-of",
        "default=noprint_wrappers=1:nokey=1",
        audio_path,
    ]
    completed = subprocess.run(
        command,
        capture_output=True,
        text=True,
        check=False,
    )
    if completed.returncode != 0:
        stderr = completed.stderr.strip() or completed.stdout.strip()
        raise RuntimeError(f"ffprobe failed: {stderr}")
    try:
        seconds = float(completed.stdout.strip())
    except ValueError as exc:
        raise RuntimeError(f"ffprobe returned invalid duration: {completed.stdout!r}") from exc
    return max(1, int(round(seconds * 1000)))
