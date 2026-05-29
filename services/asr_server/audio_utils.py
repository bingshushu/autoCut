"""Audio conversion helpers for Paraformer ASR."""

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
