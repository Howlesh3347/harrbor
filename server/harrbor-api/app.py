"""Lean no-KVM backend service for Harrbor Native (v0.2.0).

Uses SQLite for lightweight preference sync, photo library indexing (replacing
Immich Server with Google Drive originals + `_thumbs/`), cross-platform Foto
Scale job queueing, zero-custody portfolio config/state storage, host telemetry,
structured logs, and upstream Umbrel tracking.
"""

from __future__ import annotations

import json
import os
import platform
import shutil
import sqlite3
import threading
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib import request as urlrequest

from fastapi import Depends, FastAPI, Header, HTTPException, status

APP_VERSION = "0.2.0"
DB_FILE = Path(os.environ.get("HARRBOR_DB_FILE", "/data/harrbor.db"))
LEGACY_SETTINGS_FILE = Path(
    os.environ.get("HARRBOR_SETTINGS_FILE", "/data/settings.json")
)
GDRIVE_PERSONAL_PATH = Path(
    os.environ.get("HARRBOR_GDRIVE_PERSONAL", "/mnt/gdrive/Personal-Harrbor")
)
API_TOKEN = os.environ.get("HARRBOR_API_TOKEN", "")
RELEASE_CACHE_TTL_SECONDS = int(os.environ.get("HARRBOR_RELEASE_CACHE_TTL", "21600"))
QUOTES_CACHE_TTL_SECONDS = int(os.environ.get("HARRBOR_QUOTES_CACHE_TTL", "300"))
TOLA_GRAMS = 11.6638

_STARTED_AT = time.time()
_db_lock = threading.Lock()
_release_cache: dict[str, Any] = {"fetched_at": 0.0, "items": []}
_quotes_cache: dict[str, Any] = {"fetched_at": 0.0, "data": {}}

app = FastAPI(title="harrbor-api", version=APP_VERSION)


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _connect() -> sqlite3.Connection:
    DB_FILE.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(DB_FILE), check_same_thread=False)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    with _db_lock:
        conn = _connect()
        try:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS settings (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    payload_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS photos (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    drive_path TEXT NOT NULL,
                    thumb_path TEXT NOT NULL DEFAULT '',
                    sha256 TEXT NOT NULL DEFAULT '',
                    width INTEGER NOT NULL DEFAULT 0,
                    height INTEGER NOT NULL DEFAULT 0,
                    size_bytes INTEGER NOT NULL DEFAULT 0,
                    is_stacked INTEGER NOT NULL DEFAULT 0,
                    upscaled_drive_path TEXT NOT NULL DEFAULT '',
                    upscaled_label TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS foto_jobs (
                    id TEXT PRIMARY KEY,
                    file_name TEXT NOT NULL,
                    action TEXT NOT NULL,
                    model TEXT NOT NULL DEFAULT 'wonder4',
                    scale TEXT NOT NULL DEFAULT 'x6',
                    status TEXT NOT NULL DEFAULT 'queued',
                    progress REAL NOT NULL DEFAULT 0.0,
                    dimensions_label TEXT NOT NULL DEFAULT '',
                    error_message TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS portfolio_kv (
                    key TEXT PRIMARY KEY,
                    payload_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS server_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    timestamp TEXT NOT NULL,
                    source TEXT NOT NULL,
                    severity TEXT NOT NULL,
                    message TEXT NOT NULL
                );
                """
            )
            # Migrate legacy JSON settings once if DB is empty.
            cur = conn.execute("SELECT payload_json FROM settings WHERE id = 1")
            if cur.fetchone() is None:
                initial: dict[str, Any] = {
                    "shared": {},
                    "overrides": {"desktop": {}, "android": {}},
                }
                if LEGACY_SETTINGS_FILE.exists():
                    try:
                        loaded = json.loads(
                            LEGACY_SETTINGS_FILE.read_text(encoding="utf-8")
                        )
                        if isinstance(loaded, dict):
                            initial = loaded
                    except (OSError, json.JSONDecodeError):
                        pass
                conn.execute(
                    "INSERT INTO settings (id, payload_json, updated_at) VALUES (1, ?, ?)",
                    (json.dumps(initial), _utc_now()),
                )
            conn.commit()
        finally:
            conn.close()


def _log_event(source: str, severity: str, message: str) -> None:
    try:
        with _db_lock:
            conn = _connect()
            try:
                conn.execute(
                    "INSERT INTO server_logs (timestamp, source, severity, message) VALUES (?, ?, ?, ?)",
                    (_utc_now(), source, severity.upper(), message),
                )
                conn.execute(
                    "DELETE FROM server_logs WHERE id NOT IN (SELECT id FROM server_logs ORDER BY id DESC LIMIT 200)"
                )
                conn.commit()
            finally:
                conn.close()
    except sqlite3.Error:
        pass


init_db()
_log_event("harrbor-api", "INFO", f"Service initialized (v{APP_VERSION}, no KVM, no Immich).")


def require_auth(authorization: str | None = Header(default=None)) -> None:
    """Enforce Bearer token when HARRBOR_API_TOKEN is configured."""
    token = os.environ.get("HARRBOR_API_TOKEN", API_TOKEN)
    if not token:
        return
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing bearer token",
        )
    provided = authorization.removeprefix("Bearer ").strip()
    if provided != token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid bearer token",
        )


def _read_memory_stats() -> tuple[float, float]:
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


def _fetch_json(url: str, timeout: int = 8) -> Any:
    req = urlrequest.Request(
        url,
        headers={
            "Accept": "application/json",
            "User-Agent": f"harrbor-api/{APP_VERSION}",
        },
    )
    with urlrequest.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _fetch_umbrel_latest_release() -> dict[str, str]:
    data = _fetch_json("https://api.github.com/repos/getumbrel/umbrel/releases/latest")
    return {
        "repo": "getumbrel/umbrel",
        "kind": "release",
        "tag": str(data.get("tag_name", "")),
        "name": str(data.get("name", "")),
        "published_at": str(data.get("published_at", "")),
        "url": str(data.get("html_url", "")),
    }


def _fetch_umbrel_apps_latest_commit() -> dict[str, str]:
    commits = _fetch_json(
        "https://api.github.com/repos/getumbrel/umbrel-apps/commits?per_page=1"
    )
    if isinstance(commits, list) and commits:
        latest = commits[0]
        sha = str(latest.get("sha", ""))[:7]
        commit_info = latest.get("commit", {}) or {}
        message = str(commit_info.get("message", "")).splitlines()[0][:80]
        date = str((commit_info.get("author", {}) or {}).get("date", ""))
        return {
            "repo": "getumbrel/umbrel-apps",
            "kind": "commit",
            "tag": sha,
            "name": message,
            "published_at": date,
            "url": str(latest.get("html_url", "")),
        }
    return {
        "repo": "getumbrel/umbrel-apps",
        "kind": "commit",
        "tag": "",
        "name": "No commits returned",
        "published_at": "",
        "url": "https://github.com/getumbrel/umbrel-apps",
    }


def _db_ok() -> bool:
    try:
        with _db_lock:
            conn = _connect()
            try:
                conn.execute("SELECT 1").fetchone()
                return True
            finally:
                conn.close()
    except sqlite3.Error:
        return False


@app.get("/health")
def health() -> dict[str, Any]:
    return {
        "ok": True,
        "service": "harrbor-api",
        "version": APP_VERSION,
        "kvm_required": False,
        "immich_required": False,
        "db_ok": _db_ok(),
    }


@app.get("/api/v1/settings", dependencies=[Depends(require_auth)])
def get_settings() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute("SELECT payload_json FROM settings WHERE id = 1").fetchone()
            if row:
                return json.loads(row["payload_json"])
            return {"shared": {}, "overrides": {"desktop": {}, "android": {}}}
        finally:
            conn.close()


@app.put("/api/v1/settings", dependencies=[Depends(require_auth)])
def put_settings(payload: dict[str, Any]) -> dict[str, Any]:
    if "shared" not in payload or "overrides" not in payload:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Payload must include 'shared' and 'overrides' keys",
        )
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "INSERT INTO settings (id, payload_json, updated_at) VALUES (1, ?, ?) "
                "ON CONFLICT(id) DO UPDATE SET payload_json = excluded.payload_json, updated_at = excluded.updated_at",
                (json.dumps(payload), _utc_now()),
            )
            conn.commit()
        finally:
            conn.close()
    _log_event("settings-sync", "INFO", "Updated synced preference snapshot.")
    return {"ok": True, "settings": payload}


@app.get("/api/v1/system/telemetry", dependencies=[Depends(require_auth)])
def system_telemetry() -> dict[str, Any]:
    disk = shutil.disk_usage("/")
    disk_used_gb = round((disk.total - disk.free) / (1024**3), 1)
    disk_total_gb = round(disk.total / (1024**3), 1)
    mem_used_gb, mem_total_gb = _read_memory_stats()
    return {
        "host": platform.node() or "harrbor-oci",
        "os": platform.system(),
        "uptime_seconds": int(time.time() - _STARTED_AT),
        "cpu_percent": _read_cpu_load_percent(),
        "memory_used_gb": mem_used_gb,
        "memory_total_gb": mem_total_gb,
        "disk_used_gb": disk_used_gb,
        "disk_total_gb": disk_total_gb,
        "gdrive_mounted": GDRIVE_PERSONAL_PATH.exists()
        and os.path.ismount(str(GDRIVE_PERSONAL_PATH.parent)),
        "kvm_required": False,
        "immich_required": False,
    }


@app.get("/api/v1/system/logs", dependencies=[Depends(require_auth)])
def system_logs(limit: int = 50) -> dict[str, Any]:
    safe_limit = max(1, min(200, limit))
    with _db_lock:
        conn = _connect()
        try:
            rows = conn.execute(
                "SELECT id, timestamp, source, severity, message FROM server_logs ORDER BY id DESC LIMIT ?",
                (safe_limit,),
            ).fetchall()
            return {"logs": [dict(row) for row in rows]}
        finally:
            conn.close()


@app.get("/api/v1/system/umbrel-releases", dependencies=[Depends(require_auth)])
def umbrel_releases() -> dict[str, Any]:
    now = time.time()
    if (
        _release_cache["items"]
        and now - float(_release_cache["fetched_at"]) < RELEASE_CACHE_TTL_SECONDS
    ):
        return {"cached": True, "releases": _release_cache["items"]}

    items: list[dict[str, str]] = []
    for fetcher, repo in (
        (_fetch_umbrel_latest_release, "getumbrel/umbrel"),
        (_fetch_umbrel_apps_latest_commit, "getumbrel/umbrel-apps"),
    ):
        try:
            items.append(fetcher())
        except Exception as exc:  # pragma: no cover - network dependent
            items.append({"repo": repo, "tag": "", "name": "", "error": str(exc)})

    _release_cache["fetched_at"] = now
    _release_cache["items"] = items
    return {"cached": False, "releases": items}


# --- Photos Index (Replaces Immich Server; Originals Live on Google Drive) ---


@app.get("/api/v1/photos", dependencies=[Depends(require_auth)])
def list_photos() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            rows = conn.execute(
                "SELECT * FROM photos ORDER BY created_at DESC"
            ).fetchall()
            items = []
            for row in rows:
                d = dict(row)
                d["is_stacked"] = bool(d["is_stacked"])
                items.append(d)
            return {"photos": items}
        finally:
            conn.close()


@app.post("/api/v1/photos/register", dependencies=[Depends(require_auth)])
def register_photo(payload: dict[str, Any]) -> dict[str, Any]:
    title = str(payload.get("title", "")).strip()
    drive_path = str(payload.get("drive_path", "")).strip()
    if not title or not drive_path:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Both 'title' and 'drive_path' are required",
        )
    sha256 = str(payload.get("sha256", "")).strip()
    stack_with_id = str(payload.get("stack_with_id", "")).strip()
    upscaled_label = str(payload.get("upscaled_label", "Wonder 4 · 6x")).strip()

    with _db_lock:
        conn = _connect()
        try:
            if stack_with_id:
                existing = conn.execute(
                    "SELECT id FROM photos WHERE id = ?", (stack_with_id,)
                ).fetchone()
                if not existing:
                    raise HTTPException(
                        status_code=status.HTTP_404_NOT_FOUND,
                        detail="Target photo for stacking not found",
                    )
                conn.execute(
                    "UPDATE photos SET is_stacked = 1, upscaled_drive_path = ?, upscaled_label = ? WHERE id = ?",
                    (drive_path, upscaled_label, stack_with_id),
                )
                conn.commit()
                return {"ok": True, "stacked": True, "id": stack_with_id}

            if sha256:
                dup = conn.execute(
                    "SELECT id FROM photos WHERE sha256 = ?", (sha256,)
                ).fetchone()
                if dup:
                    return {"ok": True, "duplicate": True, "id": dup["id"]}

            photo_id = f"ph_{uuid.uuid4().hex[:12]}"
            conn.execute(
                """
                INSERT INTO photos (id, title, drive_path, thumb_path, sha256, width, height, size_bytes, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    photo_id,
                    title,
                    drive_path,
                    str(payload.get("thumb_path", "")),
                    sha256,
                    int(payload.get("width", 0)),
                    int(payload.get("height", 0)),
                    int(payload.get("size_bytes", 0)),
                    _utc_now(),
                ),
            )
            conn.commit()
            return {"ok": True, "duplicate": False, "id": photo_id}
        finally:
            conn.close()


@app.delete("/api/v1/photos/{photo_id}", dependencies=[Depends(require_auth)])
def delete_photo(photo_id: str) -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            cur = conn.execute("DELETE FROM photos WHERE id = ?", (photo_id,))
            conn.commit()
            if cur.rowcount == 0:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Photo not found",
                )
            return {"ok": True, "deleted": photo_id}
        finally:
            conn.close()


# --- Cross-Platform Foto Scale & Gigapixel Queue ---


@app.get("/api/v1/fotosuper/jobs", dependencies=[Depends(require_auth)])
def list_foto_jobs() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            rows = conn.execute(
                "SELECT * FROM foto_jobs ORDER BY created_at DESC"
            ).fetchall()
            jobs = [dict(row) for row in rows]
            pending = sum(1 for j in jobs if j["status"] == "queued")
            return {"jobs": jobs, "pending_count": pending}
        finally:
            conn.close()


@app.post("/api/v1/fotosuper/jobs", dependencies=[Depends(require_auth)])
def create_foto_job(payload: dict[str, Any]) -> dict[str, Any]:
    file_name = str(payload.get("file_name", "")).strip()
    if not file_name:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="'file_name' is required",
        )
    job_id = f"job_{uuid.uuid4().hex[:10]}"
    now = _utc_now()
    action = str(payload.get("action", "cloudUpscale"))
    model = str(payload.get("model", "wonder4"))
    scale = str(payload.get("scale", "x6"))
    dimensions_label = str(
        payload.get("dimensions_label")
        or (
            f"{model} · {scale} → WebP q90"
            if action == "cloudUpscale"
            else "Compress only → WebP q90"
        )
    )
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                """
                INSERT INTO foto_jobs (id, file_name, action, model, scale, status, progress, dimensions_label, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, 'queued', 0.0, ?, ?, ?)
                """,
                (job_id, file_name, action, model, scale, dimensions_label, now, now),
            )
            conn.commit()
        finally:
            conn.close()
    _log_event("fotosuper", "INFO", f"Queued job {job_id} ({file_name}).")
    return {"ok": True, "id": job_id, "status": "queued"}


@app.patch("/api/v1/fotosuper/jobs/{job_id}", dependencies=[Depends(require_auth)])
def update_foto_job(job_id: str, payload: dict[str, Any]) -> dict[str, Any]:
    allowed_status = {"queued", "processing", "completed", "failed"}
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute("SELECT * FROM foto_jobs WHERE id = ?", (job_id,)).fetchone()
            if not row:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Job not found",
                )
            new_status = str(payload.get("status", row["status"]))
            if new_status not in allowed_status:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Invalid job status",
                )
            new_progress = max(0.0, min(1.0, float(payload.get("progress", row["progress"]))))
            new_error = payload.get("error_message", row["error_message"])
            conn.execute(
                "UPDATE foto_jobs SET status = ?, progress = ?, error_message = ?, updated_at = ? WHERE id = ?",
                (new_status, new_progress, new_error, _utc_now(), job_id),
            )
            conn.commit()
            return {"ok": True, "id": job_id, "status": new_status, "progress": new_progress}
        finally:
            conn.close()


@app.post("/api/v1/fotosuper/jobs/clear-completed", dependencies=[Depends(require_auth)])
def clear_completed_foto_jobs() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            cur = conn.execute("DELETE FROM foto_jobs WHERE status = 'completed'")
            conn.commit()
            return {"ok": True, "removed": cur.rowcount}
        finally:
            conn.close()


# --- Zero-Custody Portfolio Store & Read-Only Quotes ---


def _read_portfolio_kv(key: str, fallback: dict[str, Any]) -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT payload_json FROM portfolio_kv WHERE key = ?", (key,)
            ).fetchone()
            return json.loads(row["payload_json"]) if row else fallback
        finally:
            conn.close()


def _write_portfolio_kv(key: str, payload: dict[str, Any]) -> None:
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "INSERT INTO portfolio_kv (key, payload_json, updated_at) VALUES (?, ?, ?) "
                "ON CONFLICT(key) DO UPDATE SET payload_json = excluded.payload_json, updated_at = excluded.updated_at",
                (key, json.dumps(payload), _utc_now()),
            )
            conn.commit()
        finally:
            conn.close()


@app.get("/api/v1/portfolio/config", dependencies=[Depends(require_auth)])
def get_portfolio_config() -> dict[str, Any]:
    return _read_portfolio_kv(
        "config",
        {
            "target_weights": {
                "psxDividend": 0.35,
                "psxGrowth": 0.25,
                "gold": 0.20,
                "bitcoin": 0.20,
            },
            "dca_ratio": 0.80,
            "dip_reserve_ratio": 0.20,
            "dip_reserve_cap_min": 0.10,
            "dip_reserve_cap_max": 0.15,
            "drift_band": 0.05,
        },
    )


@app.put("/api/v1/portfolio/config", dependencies=[Depends(require_auth)])
def put_portfolio_config(payload: dict[str, Any]) -> dict[str, Any]:
    _write_portfolio_kv("config", payload)
    return {"ok": True, "config": payload}


@app.get("/api/v1/portfolio/state", dependencies=[Depends(require_auth)])
def get_portfolio_state() -> dict[str, Any]:
    return _read_portfolio_kv(
        "state", {"sleeve_values_pkr": {}, "dip_reserve_pkr": 0, "binance_btc_usd": 0}
    )


@app.put("/api/v1/portfolio/state", dependencies=[Depends(require_auth)])
def put_portfolio_state(payload: dict[str, Any]) -> dict[str, Any]:
    _write_portfolio_kv("state", payload)
    return {"ok": True, "state": payload}


@app.get("/api/v1/portfolio/quotes", dependencies=[Depends(require_auth)])
def get_portfolio_quotes() -> dict[str, Any]:
    now = time.time()
    if (
        _quotes_cache["data"]
        and now - float(_quotes_cache["fetched_at"]) < QUOTES_CACHE_TTL_SECONDS
    ):
        return {"cached": True, **_quotes_cache["data"]}

    btc_usd = None
    btc_source = ""
    try:
        data = _fetch_json(
            "https://api.binance.com/api/v3/ticker/price?symbol=BTCUSDT", timeout=6
        )
        btc_usd = float(data["price"])
        btc_source = "binance"
    except Exception:
        try:
            data = _fetch_json(
                "https://api.coingecko.com/api/v3/simple/price?ids=bitcoin&vs_currencies=usd",
                timeout=6,
            )
            btc_usd = float(data["bitcoin"]["usd"])
            btc_source = "coingecko"
        except Exception:
            btc_usd = None

    usd_pkr = None
    try:
        fx = _fetch_json("https://open.er-api.com/v6/latest/USD", timeout=6)
        usd_pkr = float(fx["rates"]["PKR"])
    except Exception:
        usd_pkr = None

    payload = {
        "fetched_at": _utc_now(),
        "btc_usd": round(btc_usd, 2) if btc_usd is not None else None,
        "btc_source": btc_source,
        "usd_pkr": round(usd_pkr, 2) if usd_pkr is not None else None,
        "tola_grams": TOLA_GRAMS,
    }
    _quotes_cache["fetched_at"] = now
    _quotes_cache["data"] = payload
    return {"cached": False, **payload}
