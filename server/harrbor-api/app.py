"""Lean no-KVM backend service for Harrbor Native.

Provides bearer-protected lightweight settings sync, host telemetry,
and cached upstream Umbrel release tracking.
"""

from __future__ import annotations

import json
import os
import platform
import shutil
import time
from pathlib import Path
from typing import Any
from urllib import request as urlrequest

from fastapi import Depends, FastAPI, Header, HTTPException, status

APP_VERSION = "0.1.0"
SETTINGS_FILE = Path(os.environ.get("HARRBOR_SETTINGS_FILE", "./data/settings.json"))
API_TOKEN = os.environ.get("HARRBOR_API_TOKEN", "")
RELEASE_CACHE_TTL_SECONDS = int(os.environ.get("HARRBOR_RELEASE_CACHE_TTL", "21600"))

_STARTED_AT = time.time()
_release_cache: dict[str, Any] = {"fetched_at": 0.0, "items": []}

app = FastAPI(title="harrbor-api", version=APP_VERSION)


def require_auth(authorization: str | None = Header(default=None)) -> None:
    """Enforce Bearer token when HARRBOR_API_TOKEN is configured."""
    if not API_TOKEN:
        return
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing bearer token",
        )
    provided = authorization.removeprefix("Bearer ").strip()
    if provided != API_TOKEN:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid bearer token",
        )


def _read_settings() -> dict[str, Any]:
    if not SETTINGS_FILE.exists():
        return {"shared": {}, "overrides": {"desktop": {}, "android": {}}}
    try:
        data = json.loads(SETTINGS_FILE.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            return data
    except (OSError, json.JSONDecodeError):
        pass
    return {"shared": {}, "overrides": {"desktop": {}, "android": {}}}


def _write_settings(payload: dict[str, Any]) -> None:
    SETTINGS_FILE.parent.mkdir(parents=True, exist_ok=True)
    SETTINGS_FILE.write_text(json.dumps(payload, indent=2), encoding="utf-8")


def _read_memory_stats() -> tuple[float, float]:
    """Return (used_gb, total_gb) with stdlib Linux /proc/meminfo support."""
    meminfo = Path("/proc/meminfo")
    if meminfo.exists():
        try:
            values: dict[str, int] = {}
            for line in meminfo.read_text(encoding="utf-8").splitlines():
                parts = line.split(":")
                if len(parts) == 2:
                    key = parts[0].strip()
                    kb = parts[1].strip().split()[0]
                    values[key] = int(kb)
            total_kb = values.get("MemTotal", 0)
            avail_kb = values.get("MemAvailable", values.get("MemFree", 0))
            if total_kb > 0:
                total_gb = total_kb / (1024 * 1024)
                used_gb = max(0, total_kb - avail_kb) / (1024 * 1024)
                return round(used_gb, 2), round(total_gb, 2)
        except (OSError, ValueError):
            pass
    return 0.0, 0.0


def _read_cpu_load_percent() -> float:
    try:
        load1, _, _ = os.getloadavg()
        cpus = os.cpu_count() or 1
        return round(min(100.0, (load1 / cpus) * 100.0), 1)
    except (AttributeError, OSError):
        return 0.0


def _fetch_latest_release(repo: str) -> dict[str, str]:
    url = f"https://api.github.com/repos/{repo}/releases/latest"
    req = urlrequest.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": f"harrbor-api/{APP_VERSION}",
        },
    )
    with urlrequest.urlopen(req, timeout=8) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return {
        "repo": repo,
        "tag": str(data.get("tag_name", "")),
        "name": str(data.get("name", "")),
        "published_at": str(data.get("published_at", "")),
        "url": str(data.get("html_url", "")),
    }


@app.get("/health")
def health() -> dict[str, Any]:
    return {
        "ok": True,
        "service": "harrbor-api",
        "version": APP_VERSION,
        "kvm_required": False,
    }


@app.get("/api/v1/settings", dependencies=[Depends(require_auth)])
def get_settings() -> dict[str, Any]:
    return _read_settings()


@app.put("/api/v1/settings", dependencies=[Depends(require_auth)])
def put_settings(payload: dict[str, Any]) -> dict[str, Any]:
    if "shared" not in payload or "overrides" not in payload:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Payload must include 'shared' and 'overrides' keys",
        )
    _write_settings(payload)
    return {"ok": True, "settings": payload}


@app.get("/api/v1/system/telemetry", dependencies=[Depends(require_auth)])
def system_telemetry() -> dict[str, Any]:
    disk = shutil.disk_usage("/")
    disk_used_gb = round((disk.total - disk.free) / (1024**3), 1)
    disk_total_gb = round(disk.total / (1024**3), 1)
    mem_used_gb, mem_total_gb = _read_memory_stats()
    return {
        "host": platform.node() or "harrbor-vps",
        "os": platform.system(),
        "uptime_seconds": int(time.time() - _STARTED_AT),
        "cpu_percent": _read_cpu_load_percent(),
        "memory_used_gb": mem_used_gb,
        "memory_total_gb": mem_total_gb,
        "disk_used_gb": disk_used_gb,
        "disk_total_gb": disk_total_gb,
        "kvm_required": False,
    }


@app.get("/api/v1/system/umbrel-releases", dependencies=[Depends(require_auth)])
def umbrel_releases() -> dict[str, Any]:
    now = time.time()
    if now - float(_release_cache["fetched_at"]) < RELEASE_CACHE_TTL_SECONDS:
        return {"cached": True, "releases": _release_cache["items"]}

    items: list[dict[str, str]] = []
    for repo in ("getumbrel/umbrel", "getumbrel/umbrel-apps"):
        try:
            items.append(_fetch_latest_release(repo))
        except Exception as exc:  # pragma: no cover - network dependent
            items.append({"repo": repo, "tag": "", "name": "", "error": str(exc)})

    _release_cache["fetched_at"] = now
    _release_cache["items"] = items
    return {"cached": False, "releases": items}
