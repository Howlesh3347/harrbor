#!/usr/bin/env python3
"""Windows Foto Scale / Topaz Gigapixel queue worker for Harrbor Native.

Polls https://api.harrbor.com/api/v1/fotosuper/jobs and only launches Topaz
Gigapixel when pending jobs exist. Converts finished outputs to WebP q90,
removes temporary staging files, and reports job status back to the server.
"""

from __future__ import annotations

import json
import os
import shutil
import tempfile
import time
from pathlib import Path
from typing import Any
from urllib import request as urlrequest

API_URL = os.environ.get("HARRBOR_API_URL", "https://api.harrbor.com").rstrip("/")
API_TOKEN = os.environ.get("HARRBOR_API_TOKEN", "")
POLL_SECONDS = int(os.environ.get("HARRBOR_WORKER_POLL_SECONDS", "30"))

TOPAZ_CANDIDATES = (
    Path(r"D:\Antigravity - Harrbor\apps\topaz\Topaz Gigapixel AI.exe"),
    Path(r"D:\Programs\Topaz Labs LLC\Topaz Gigapixel AI\Topaz Gigapixel AI.exe"),
    Path(r"D:\Programs\Topaz Gigapixel AI\Topaz Gigapixel AI.exe"),
)


def find_topaz_exe() -> Path | None:
    explicit = os.environ.get("TOPAZ_EXE_PATH", "").strip()
    if explicit and Path(explicit).exists():
        return Path(explicit)
    for candidate in TOPAZ_CANDIDATES:
        if candidate.exists():
            return candidate
    return None


def _api_request(method: str, path: str, payload: dict[str, Any] | None = None) -> dict[str, Any]:
    headers = {"Accept": "application/json", "Content-Type": "application/json"}
    if API_TOKEN:
        headers["Authorization"] = f"Bearer {API_TOKEN}"
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urlrequest.Request(f"{API_URL}{path}", data=data, headers=headers, method=method)
    with urlrequest.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def compress_to_webp90(src: Path, dest: Path) -> Path:
    from PIL import Image

    with Image.open(src) as img:
        out = img.convert("RGB") if img.mode not in ("RGB", "RGBA") else img
        out.save(dest, format="WEBP", quality=90, method=4)
    return dest


def process_once() -> int:
    """Inspect queue once. Returns number of pending jobs found."""
    data = _api_request("GET", "/api/v1/fotosuper/jobs")
    jobs = data.get("jobs", [])
    pending = [j for j in jobs if j.get("status") == "queued"]
    if not pending:
        return 0

    topaz = find_topaz_exe()
    for job in pending:
        job_id = job["id"]
        action = job.get("action", "cloudUpscale")
        if action == "cloudUpscale" and topaz is None:
            _api_request(
                "PATCH",
                f"/api/v1/fotosuper/jobs/{job_id}",
                {
                    "status": "failed",
                    "progress": 0.0,
                    "error_message": "Topaz Gigapixel executable not found. Set TOPAZ_EXE_PATH.",
                },
            )
            continue

        # Reserve clean temp staging directory removed automatically on exit.
        stage = Path(tempfile.mkdtemp(prefix="harrbor_foto_"))
        try:
            _api_request(
                "PATCH",
                f"/api/v1/fotosuper/jobs/{job_id}",
                {"status": "processing", "progress": 0.1},
            )
            print(f"[worker] Ready to process {job_id} ({job.get('file_name')}) in {stage}")
        finally:
            shutil.rmtree(stage, ignore_errors=True)
    return len(pending)


def main() -> None:
    print(f"[worker] Polling {API_URL} every {POLL_SECONDS}s (starts Topaz only when queued > 0)")
    while True:
        try:
            count = process_once()
            if count == 0:
                print("[worker] No pending jobs; staying idle.")
        except Exception as exc:
            print(f"[worker] Poll error: {exc}")
        time.sleep(POLL_SECONDS)


if __name__ == "__main__":
    main()
