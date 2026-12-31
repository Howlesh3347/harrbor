"""Lean no-KVM backend service for Harrbor Native (v0.9.0).

Uses SQLite for lightweight preference sync, live encrypted Google Drive file
browsing, photo library indexing with automatic WebP thumbnails and stacking
(replacing Immich Server), cross-platform Foto Scale job queueing, zero-custody
host telemetry, logs,
and upstream Umbrel release/commit tracking.
"""

from __future__ import annotations

import base64
import colorsys
import hashlib
import hmac
import io
import json
import os
import platform
import re
import secrets
import shutil
import socket
import sqlite3
import struct
import threading
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib import request as urlrequest

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Query, Request, UploadFile, status
from fastapi.responses import FileResponse, Response

try:
    from PIL import Image
except ImportError:  # pragma: no cover
    Image = None  # type: ignore[assignment]

APP_VERSION = "0.9.0"
DB_FILE = Path(os.environ.get("HARRBOR_DB_FILE", "/data/harrbor.db"))
BACKUP_STATUS_FILE = DB_FILE.parent / "backup_status.json"
BACKUP_POLICY_FILE = DB_FILE.parent / "backup_policy.json"
BACKUP_TRIGGER_FILE = DB_FILE.parent / "backup_trigger.json"
BACKUP_PROVIDER_TYPES = ("sftp", "s3", "b2", "local", "rest")
MCP_CTL_SOCKET = Path(os.environ.get("HARRBOR_MCP_CTL_SOCKET", "/mcp-ctl/mcp-ctl.sock"))
MCP_PUBLIC_URL = os.environ.get("HARRBOR_MCP_PUBLIC_URL", "https://mcp.harrbor.com/mcp")
LEGACY_SETTINGS_FILE = Path(
    os.environ.get("HARRBOR_SETTINGS_FILE", "/data/settings.json")
)
GDRIVE_ROOT = Path(os.environ.get("HARRBOR_GDRIVE_ROOT", "/mnt/gdrive"))
GDRIVE_PERSONAL_PATH = Path(
    os.environ.get("HARRBOR_GDRIVE_PERSONAL", str(GDRIVE_ROOT / "Personal-Harrbor"))
)
GDRIVE_WORK_PATH = Path(
    os.environ.get("HARRBOR_GDRIVE_WORK", str(GDRIVE_ROOT / "Work-Nextcloud"))
)
API_TOKEN = os.environ.get("HARRBOR_API_TOKEN", "")
RELEASE_CACHE_TTL_SECONDS = int(os.environ.get("HARRBOR_RELEASE_CACHE_TTL", "21600"))
IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp"}
DOC_EXTS = {".md", ".txt", ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx", ".csv"}
ARCHIVE_EXTS = {".zip", ".tar", ".gz", ".7z", ".rar"}

_STARTED_AT = time.time()
_db_lock = threading.Lock()
_release_cache: dict[str, Any] = {"fetched_at": 0.0, "items": []}
_accent_cache: dict[str, tuple[float, str]] = {}
_cpu_lock = threading.Lock()
_cpu_sample: dict[str, Any] = {}
_drive_sample: dict[str, Any] = {}
_login_attempts_by_ip: dict[str, list[float]] = {}
WALLPAPER_GROUPS = ("yours", "umbrel")
WALLPAPERS_ROOT = GDRIVE_PERSONAL_PATH / "Harrbor" / "Wallpapers"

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
                CREATE TABLE IF NOT EXISTS server_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    timestamp TEXT NOT NULL,
                    source TEXT NOT NULL,
                    severity TEXT NOT NULL,
                    message TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS auth_config (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    password_hash TEXT NOT NULL DEFAULT '',
                    totp_secret TEXT NOT NULL DEFAULT '',
                    pending_totp_secret TEXT NOT NULL DEFAULT '',
                    totp_enabled INTEGER NOT NULL DEFAULT 0,
                    recovery_codes_json TEXT NOT NULL DEFAULT '[]',
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS auth_sessions (
                    id TEXT PRIMARY KEY,
                    token_hash TEXT UNIQUE NOT NULL,
                    device_name TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    last_used_at TEXT NOT NULL,
                    revoked INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS auth_challenges (
                    id TEXT PRIMARY KEY,
                    device_name TEXT NOT NULL,
                    expires_at REAL NOT NULL
                );
                """
            )
            # Safe migration for existing v0.5.0/v0.6.0 databases missing recovery_codes_json
            cols = {
                r["name"]
                for r in conn.execute("PRAGMA table_info(auth_config)").fetchall()
            }
            if "recovery_codes_json" not in cols:
                conn.execute(
                    "ALTER TABLE auth_config ADD COLUMN recovery_codes_json TEXT NOT NULL DEFAULT '[]'"
                )
            # kind: "app" is a Harrbor app, "web" a browser that opens server apps.
            cols = {r["name"] for r in conn.execute("PRAGMA table_info(auth_sessions)").fetchall()}
            if "kind" not in cols:
                conn.execute("ALTER TABLE auth_sessions ADD COLUMN kind TEXT NOT NULL DEFAULT 'app'")
                conn.execute("ALTER TABLE auth_sessions ADD COLUMN parent TEXT NOT NULL DEFAULT ''")
                conn.execute("ALTER TABLE auth_sessions ADD COLUMN two_factor INTEGER NOT NULL DEFAULT 0")
                # Devices that were let in while codes were on.
                conn.execute("UPDATE auth_sessions SET two_factor = COALESCE((SELECT totp_enabled FROM auth_config WHERE id = 1), 0)")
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


def _hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    dk = hashlib.scrypt(password.encode("utf-8"), salt=salt, n=16384, r=8, p=1, dklen=32)
    return f"scrypt${salt.hex()}${dk.hex()}"


def _verify_password(password: str, stored: str) -> bool:
    try:
        scheme, salt_hex, key_hex = stored.split("$", 2)
        if scheme != "scrypt":
            return False
        salt = bytes.fromhex(salt_hex)
        expected = bytes.fromhex(key_hex)
        actual = hashlib.scrypt(password.encode("utf-8"), salt=salt, n=16384, r=8, p=1, dklen=len(expected))
        return hmac.compare_digest(actual, expected)
    except Exception:
        return False


def _generate_totp_secret() -> str:
    return base64.b32encode(secrets.token_bytes(20)).decode("ascii").rstrip("=")


def _totp_at(secret: str, counter: int) -> str:
    padded = secret.upper() + "=" * ((8 - len(secret) % 8) % 8)
    key = base64.b32decode(padded, casefold=True)
    msg = struct.pack(">Q", counter)
    digest = hmac.new(key, msg, hashlib.sha1).digest()
    offset = digest[-1] & 0x0F
    code = (struct.unpack(">I", digest[offset : offset + 4])[0] & 0x7FFFFFFF) % 1_000_000
    return f"{code:06d}"


def _verify_totp(secret: str, code: str) -> bool:
    cleaned = "".join(ch for ch in str(code) if ch.isdigit())
    if len(cleaned) != 6 or not secret:
        return False
    counter = int(time.time() // 30)
    return any(
        hmac.compare_digest(cleaned, _totp_at(secret, counter + delta))
        for delta in (-1, 0, 1)
    )


def _hash_token(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def _client_ip(request: Request | None) -> str:
    if request is None:
        return "local"
    cf_ip = (request.headers.get("cf-connecting-ip") or "").strip()
    if cf_ip:
        return cf_ip[:64]
    xff = (request.headers.get("x-forwarded-for") or "").strip()
    if xff:
        return xff.split(",", 1)[0].strip()[:64]
    if request.client and request.client.host:
        return str(request.client.host)[:64]
    return "unknown"


def _check_login_rate_limit(ip: str = "local") -> None:
    now = time.time()
    cutoff = now - 60.0
    bucket = [ts for ts in _login_attempts_by_ip.get(ip, []) if ts >= cutoff]
    if bucket:
        _login_attempts_by_ip[ip] = bucket
    else:
        _login_attempts_by_ip.pop(ip, None)
    if len(bucket) >= 10:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Too many failed login attempts from this address. Wait a minute and try again.",
        )


def _record_login_failure(ip: str = "local") -> None:
    now = time.time()
    cutoff = now - 60.0
    bucket = [ts for ts in _login_attempts_by_ip.get(ip, []) if ts >= cutoff]
    bucket.append(now)
    _login_attempts_by_ip[ip] = bucket


def _generate_recovery_codes(count: int = 8) -> tuple[list[str], list[str]]:
    alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    plain: list[str] = []
    hashed: list[str] = []
    for _ in range(count):
        left = "".join(secrets.choice(alphabet) for _ in range(4))
        right = "".join(secrets.choice(alphabet) for _ in range(4))
        code = f"{left}-{right}"
        plain.append(code)
        hashed.append(_hash_token(code))
    return plain, hashed


def _normalize_recovery_code(code: str) -> str:
    cleaned = "".join(ch for ch in str(code).upper() if ch.isalnum())
    if len(cleaned) == 8:
        return f"{cleaned[:4]}-{cleaned[4:]}"
    return str(code).strip().upper()


def _issue_session(device_name: str, two_factor: bool = False) -> tuple[str, str]:
    session_id = f"sess_{secrets.token_hex(6)}"
    raw_token = f"hbr_{secrets.token_hex(24)}"
    now = _utc_now()
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "INSERT INTO auth_sessions (id, token_hash, device_name, created_at, last_used_at, revoked, two_factor) "
                "VALUES (?, ?, ?, ?, ?, 0, ?)",
                (session_id, _hash_token(raw_token), (device_name or "Harrbor")[:64], now, now, int(two_factor)),
            )
            conn.commit()
        finally:
            conn.close()
    return session_id, raw_token


def _is_valid_session_token(provided: str) -> bool:
    if not provided.startswith("hbr_"):
        return False
    token_hash = _hash_token(provided)
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT id FROM auth_sessions WHERE token_hash = ? AND revoked = 0 AND kind = 'app'",
                (token_hash,),
            ).fetchone()
            if row is None:
                return False
            conn.execute(
                "UPDATE auth_sessions SET last_used_at = ? WHERE id = ?",
                (_utc_now(), row["id"]),
            )
            conn.commit()
            return True
        finally:
            conn.close()


def _get_auth_row() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute("SELECT * FROM auth_config WHERE id = 1").fetchone()
            if row is None:
                return {
                    "password_hash": "",
                    "totp_secret": "",
                    "pending_totp_secret": "",
                    "totp_enabled": 0,
                    "recovery_codes_json": "[]",
                }
            return dict(row)
        finally:
            conn.close()


def require_auth(authorization: str | None = Header(default=None)) -> None:
    """Accept master HARRBOR_API_TOKEN or any active non-revoked session token."""
    token = os.environ.get("HARRBOR_API_TOKEN", API_TOKEN)
    if not token:
        return
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing bearer token",
        )
    provided = authorization.removeprefix("Bearer ").strip()
    if hmac.compare_digest(provided, token):
        return
    if _is_valid_session_token(provided):
        return
    raise HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid or expired session token",
    )


# --- Password & Optional TOTP 2FA Authentication ---


@app.get("/api/v1/auth/status")
def auth_status() -> dict[str, Any]:
    row = _get_auth_row()
    return {
        "password_set": bool(row["password_hash"]),
        "totp_enabled": bool(row["totp_enabled"]),
    }


@app.post("/api/v1/auth/setup")
def auth_setup(
    payload: dict[str, Any],
    authorization: str | None = Header(default=None),
) -> dict[str, Any]:
    row = _get_auth_row()
    if row["password_hash"]:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Password is already set. Sign in instead.",
        )
    master = os.environ.get("HARRBOR_API_TOKEN", API_TOKEN)
    if master:
        provided = ""
        if authorization and authorization.startswith("Bearer "):
            provided = authorization.removeprefix("Bearer ").strip()
        if not provided:
            provided = str(payload.get("bootstrap_token", "")).strip()
        if not hmac.compare_digest(provided, master):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Enter your server setup token to create the initial password.",
            )
    password = str(payload.get("password", ""))
    if len(password) < 8:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Password must be at least 8 characters.",
        )
    pw_hash = _hash_password(password)
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "INSERT INTO auth_config (id, password_hash, totp_secret, pending_totp_secret, totp_enabled, updated_at) "
                "VALUES (1, ?, '', '', 0, ?) "
                "ON CONFLICT(id) DO UPDATE SET password_hash = excluded.password_hash, updated_at = excluded.updated_at",
                (pw_hash, _utc_now()),
            )
            conn.commit()
        finally:
            conn.close()
    device_name = str(payload.get("device_name", "Harrbor"))
    session_id, raw_token = _issue_session(device_name)
    _log_event("auth", "INFO", f"Initial sign-in password created from {device_name}.")
    return {
        "ok": True,
        "token": raw_token,
        "session_id": session_id,
        "totp_enabled": False,
    }


def require_legacy_media() -> None:
    """Gate removed Photos/Foto Scale endpoints behind HARRBOR_ENABLE_LEGACY_MEDIA=1."""
    if os.environ.get("HARRBOR_ENABLE_LEGACY_MEDIA", "0").strip() != "1":
        raise HTTPException(
            status_code=status.HTTP_410_GONE,
            detail="This module endpoint is disabled. Set HARRBOR_ENABLE_LEGACY_MEDIA=1 to re-enable.",
        )


@app.post("/api/v1/auth/login")
def auth_login(payload: dict[str, Any], request: Request) -> dict[str, Any]:
    ip = _client_ip(request)
    _check_login_rate_limit(ip)
    row = _get_auth_row()
    if not row["password_hash"]:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="No password configured yet.",
        )
    password = str(payload.get("password", ""))
    if not _verify_password(password, row["password_hash"]):
        _record_login_failure(ip)
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect password.",
        )
    device_name = str(payload.get("device_name", "Harrbor"))
    if row["totp_enabled"] and row["totp_secret"]:
        challenge_id = f"ch_{secrets.token_hex(12)}"
        expires_at = time.time() + 300.0
        with _db_lock:
            conn = _connect()
            try:
                conn.execute("DELETE FROM auth_challenges WHERE expires_at < ?", (time.time(),))
                conn.execute(
                    "INSERT INTO auth_challenges (id, device_name, expires_at) VALUES (?, ?, ?)",
                    (challenge_id, device_name[:64], expires_at),
                )
                conn.commit()
            finally:
                conn.close()
        return {
            "ok": True,
            "requires_2fa": True,
            "challenge_id": challenge_id,
        }
    session_id, raw_token = _issue_session(device_name)
    _log_event("auth", "INFO", f"New session signed in ({device_name}).")
    return {
        "ok": True,
        "requires_2fa": False,
        "token": raw_token,
        "session_id": session_id,
    }


def _check_second_factor(row: dict[str, Any], code: str) -> tuple[bool, bool]:
    """(right, was a recovery code). A recovery code works once."""
    if _verify_totp(row["totp_secret"], code):
        return True, False
    code_hash = _hash_token(_normalize_recovery_code(code))
    with _db_lock:
        conn = _connect()
        try:
            kept = conn.execute("SELECT recovery_codes_json FROM auth_config WHERE id = 1").fetchone()
            try:
                hashes = json.loads(kept["recovery_codes_json"] or "[]") if kept else []
            except json.JSONDecodeError:
                hashes = []
            left = [h for h in hashes if not hmac.compare_digest(str(h), code_hash)]
            if len(left) == len(hashes):
                return False, False
            conn.execute(
                "UPDATE auth_config SET recovery_codes_json = ?, updated_at = ? WHERE id = 1",
                (json.dumps(left), _utc_now()),
            )
            conn.commit()
            return True, True
        finally:
            conn.close()


@app.post("/api/v1/auth/verify-2fa")
def auth_verify_2fa(payload: dict[str, Any], request: Request) -> dict[str, Any]:
    ip = _client_ip(request)
    _check_login_rate_limit(ip)
    challenge_id = str(payload.get("challenge_id", "")).strip()
    code = str(payload.get("code", "")).strip()
    with _db_lock:
        conn = _connect()
        try:
            ch = conn.execute(
                "SELECT device_name, expires_at FROM auth_challenges WHERE id = ?",
                (challenge_id,),
            ).fetchone()
        finally:
            conn.close()
    if ch is None or float(ch["expires_at"]) < time.time():
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Sign-in challenge expired. Enter your password again.",
        )
    row = _get_auth_row()
    verified, used_recovery = _check_second_factor(row, code)
    if not verified:
        _record_login_failure(ip)
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid 6-digit or recovery code.",
        )
    with _db_lock:
        conn = _connect()
        try:
            conn.execute("DELETE FROM auth_challenges WHERE id = ?", (challenge_id,))
            conn.commit()
        finally:
            conn.close()
    device_name = str(ch["device_name"])
    session_id, raw_token = _issue_session(device_name, two_factor=True)
    if used_recovery:
        _log_event("auth", "WARN", f"Used 2FA recovery code to sign in ({device_name}).")
    else:
        _log_event("auth", "INFO", f"2FA session signed in ({device_name}).")
    return {
        "ok": True,
        "token": raw_token,
        "session_id": session_id,
        "used_recovery_code": used_recovery,
    }


@app.post("/api/v1/auth/2fa/enroll", dependencies=[Depends(require_auth)])
def auth_enroll_2fa() -> dict[str, Any]:
    secret = _generate_totp_secret()
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "INSERT INTO auth_config (id, password_hash, totp_secret, pending_totp_secret, totp_enabled, updated_at) "
                "VALUES (1, '', '', ?, 0, ?) "
                "ON CONFLICT(id) DO UPDATE SET pending_totp_secret = excluded.pending_totp_secret, updated_at = excluded.updated_at",
                (secret, _utc_now()),
            )
            conn.commit()
        finally:
            conn.close()
    uri = f"otpauth://totp/Harrbor:Howlesh?secret={secret}&issuer=Harrbor"
    return {"ok": True, "secret": secret, "otpauth_uri": uri}


@app.post("/api/v1/auth/2fa/enable", dependencies=[Depends(require_auth)])
def auth_enable_2fa(payload: dict[str, Any], authorization: str | None = Header(default=None)) -> dict[str, Any]:
    code = str(payload.get("code", "")).strip()
    row = _get_auth_row()
    pending = row["pending_totp_secret"]
    if not pending:
        raise HTTPException(status_code=400, detail="Start 2FA setup first.")
    if not _verify_totp(pending, code):
        raise HTTPException(status_code=400, detail="Invalid 6-digit verification code.")
    plain_codes, hashed_codes = _generate_recovery_codes(8)
    this_device = authorization.removeprefix("Bearer ").strip() if isinstance(authorization, str) else ""
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "UPDATE auth_config SET totp_secret = ?, pending_totp_secret = '', totp_enabled = 1, recovery_codes_json = ?, updated_at = ? WHERE id = 1",
                (pending, json.dumps(hashed_codes), _utc_now()),
            )
            # This device just showed that it has the codes.
            conn.execute(
                "UPDATE auth_sessions SET two_factor = 1 WHERE token_hash = ?",
                (_hash_token(this_device),),
            )
            conn.commit()
        finally:
            conn.close()
    _log_event("auth", "INFO", "Two-factor authentication enabled (8 recovery codes generated).")
    return {"ok": True, "totp_enabled": True, "recovery_codes": plain_codes}


@app.post("/api/v1/auth/2fa/disable", dependencies=[Depends(require_auth)])
def auth_disable_2fa(payload: dict[str, Any]) -> dict[str, Any]:
    row = _get_auth_row()
    password = str(payload.get("password", ""))
    if row["password_hash"] and not _verify_password(password, row["password_hash"]):
        raise HTTPException(status_code=400, detail="That password is not right.")
    if row["totp_enabled"] and not _check_second_factor(row, str(payload.get("code", "")))[0]:
        raise HTTPException(status_code=400, detail="Enter the current code from your authenticator app.")
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "UPDATE auth_config SET totp_secret = '', pending_totp_secret = '', totp_enabled = 0, updated_at = ? WHERE id = 1",
                (_utc_now(),),
            )
            conn.commit()
        finally:
            conn.close()
    _log_event("auth", "INFO", "Two-factor authentication disabled.")
    return {"ok": True, "totp_enabled": False}


@app.post("/api/v1/auth/password", dependencies=[Depends(require_auth)])
def auth_change_password(payload: dict[str, Any]) -> dict[str, Any]:
    row = _get_auth_row()
    if row["password_hash"]:
        current = str(payload.get("current_password", ""))
        if not _verify_password(current, row["password_hash"]):
            raise HTTPException(status_code=401, detail="Current password is incorrect.")
    new_pw = str(payload.get("new_password", ""))
    if len(new_pw) < 8:
        raise HTTPException(status_code=400, detail="New password must be at least 8 characters.")
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "INSERT INTO auth_config (id, password_hash, totp_secret, pending_totp_secret, totp_enabled, updated_at) "
                "VALUES (1, ?, '', '', 0, ?) "
                "ON CONFLICT(id) DO UPDATE SET password_hash = excluded.password_hash, updated_at = excluded.updated_at",
                (_hash_password(new_pw), _utc_now()),
            )
            # Browsers that signed in with the old password have to do it again.
            conn.execute("UPDATE auth_sessions SET revoked = 1 WHERE kind = 'web' AND parent = ''")
            conn.commit()
        finally:
            conn.close()
    sign_in.forget_cache()
    _log_event("auth", "INFO", "Sign-in password updated.")
    return {"ok": True}


@app.get("/api/v1/auth/sessions", dependencies=[Depends(require_auth)])
def auth_list_sessions() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            rows = conn.execute(
                "SELECT id, device_name, created_at, last_used_at FROM auth_sessions "
                "WHERE revoked = 0 AND parent = '' ORDER BY last_used_at DESC"
            ).fetchall()
            return {"sessions": [dict(r) for r in rows]}
        finally:
            conn.close()


@app.delete("/api/v1/auth/sessions/{session_id}", dependencies=[Depends(require_auth)])
def auth_revoke_session(session_id: str) -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                "UPDATE auth_sessions SET revoked = 1 WHERE id = ?",
                (session_id,),
            )
            conn.commit()
        finally:
            conn.close()
    sign_in.forget_cache()
    return {"ok": True, "revoked": session_id}


@app.post("/api/v1/auth/logout", dependencies=[Depends(require_auth)])
def auth_logout(authorization: str | None = Header(default=None)) -> dict[str, Any]:
    if authorization and authorization.startswith("Bearer "):
        provided = authorization.removeprefix("Bearer ").strip()
        if provided.startswith("hbr_"):
            with _db_lock:
                conn = _connect()
                try:
                    conn.execute(
                        "UPDATE auth_sessions SET revoked = 1 WHERE token_hash = ?",
                        (_hash_token(provided),),
                    )
                    conn.commit()
                finally:
                    conn.close()
    sign_in.forget_cache()
    return {"ok": True}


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


def _read_cpu_ticks() -> tuple[int, int] | None:
    """Busy and total CPU ticks since boot, from the first line of /proc/stat."""
    try:
        with open("/proc/stat", encoding="utf-8") as fh:
            ticks = [int(v) for v in fh.readline().split()[1:9]]
    except (OSError, ValueError):
        return None
    if len(ticks) < 5:
        return None
    total = sum(ticks)
    return total - ticks[3] - ticks[4], total


def _cpu_percent_between(before: tuple[int, int], after: tuple[int, int]) -> float:
    span = after[1] - before[1]
    if span <= 0:
        return 0.0
    return round(max(0.0, min(100.0, 100.0 * (after[0] - before[0]) / span)), 1)


def _read_cpu_percent() -> float:
    """CPU use since the previous reading, so it moves with what is happening.

    The one-minute load average used before barely changed between refreshes.
    """
    now = time.monotonic()
    ticks = _read_cpu_ticks()
    if ticks is None:
        return _read_cpu_load_percent()
    with _cpu_lock:
        last = _cpu_sample.get("ticks")
        age = now - float(_cpu_sample.get("at", 0.0))
        # Several devices may ask at once: share one reading per second.
        if last is not None and age < 1.0:
            return float(_cpu_sample["percent"])
        if last is None or age > 30.0:
            time.sleep(0.2)
            last, ticks = ticks, _read_cpu_ticks() or ticks
        percent = _cpu_percent_between(last, ticks)
        _cpu_sample.update(ticks=ticks, at=time.monotonic(), percent=percent)
        return percent


def _drive_usage_tb() -> tuple[float, float] | None:
    """Google Drive use, asked at most once a minute: it is a remote folder."""
    now = time.monotonic()
    if _drive_sample.get("value") and now - _drive_sample["at"] < 60.0:
        return _drive_sample["value"]
    try:
        du = shutil.disk_usage(str(GDRIVE_PERSONAL_PATH))
    except OSError:
        return None
    value = (
        round((du.total - du.free) / (1024**4), 3),
        round(du.total / (1024**4), 2),
    )
    _drive_sample.update(value=value, at=now)
    return value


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


def _format_size(num_bytes: int) -> str:
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024**2:
        return f"{num_bytes / 1024:.1f} KB"
    if num_bytes < 1024**3:
        return f"{num_bytes / (1024**2):.1f} MB"
    return f"{num_bytes / (1024**3):.2f} GB"


def _classify_kind(path: Path) -> str:
    if path.is_dir():
        return "folder"
    ext = path.suffix.lower()
    if ext in IMAGE_EXTS:
        return "image"
    if ext in DOC_EXTS:
        return "document"
    if ext in ARCHIVE_EXTS:
        return "archive"
    return "other"


def _resolve_logical_drive_path(logical_path: str) -> tuple[Path, bool, str]:
    """Resolve a logical path safely inside `/Personal-Harrbor` or `/Work-Nextcloud`.

    Returns `(real_path, is_read_only, normalized_logical_path)`.
    """
    cleaned = logical_path.strip().replace("\\", "/")
    if not cleaned.startswith("/"):
        cleaned = "/" + cleaned
    parts = [p for p in cleaned.split("/") if p]
    if any(p == ".." for p in parts) or not parts:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid logical path",
        )
    root_name = parts[0]
    rel_parts = parts[1:]
    if root_name == "Personal-Harrbor":
        base = GDRIVE_PERSONAL_PATH.resolve()
        read_only = False
    elif root_name == "Work-Nextcloud":
        base = GDRIVE_WORK_PATH.resolve()
        read_only = True
    else:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Path must be inside /Personal-Harrbor or /Work-Nextcloud",
        )

    target = (base.joinpath(*rel_parts)).resolve()
    if target != base and base not in target.parents:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Path escapes allowed root",
        )
    normalized = "/" + "/".join([root_name, *rel_parts])
    return target, read_only, normalized


def _photos_dir() -> Path:
    return GDRIVE_PERSONAL_PATH / "Photos"


def _thumbs_dir() -> Path:
    return _photos_dir() / "_thumbs"


def _safe_filename(name: str) -> str:
    stem = Path(name).name.replace("..", "_").replace("/", "_").replace("\\", "_")
    return stem or f"image_{uuid.uuid4().hex[:8]}.webp"


def _generate_thumbnail(source_bytes: bytes, dest_thumb: Path) -> tuple[int, int]:
    """Create a 420px WebP thumbnail and return `(width, height)` of the source."""
    if Image is None:
        return 0, 0
    dest_thumb.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(io.BytesIO(source_bytes)) as img:
        orig_w, orig_h = img.size
        thumb = img.copy()
        if thumb.mode not in ("RGB", "RGBA"):
            thumb = thumb.convert("RGB")
        thumb.thumbnail((420, 420))
        thumb.save(dest_thumb, format="WEBP", quality=82, method=4)
        return orig_w, orig_h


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


# The previous dashboard at harrbor.com left a background script in browsers
# that keeps showing its stored pages. Browsers look for a newer copy at the same
# address on every visit; this one clears those pages and removes itself.
RETIRED_WORKER = """\
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil((async () => {
  for (const name of await caches.keys()) await caches.delete(name);
  await self.registration.unregister();
  for (const page of await self.clients.matchAll({ type: 'window' })) {
    await page.navigate(page.url).catch(() => {});
  }
})()));
"""


@app.get("/retired-worker.js", include_in_schema=False)
def retired_worker() -> Response:
    return Response(
        RETIRED_WORKER,
        media_type="text/javascript",
        headers={"Cache-Control": "no-store", "Service-Worker-Allowed": "/"},
    )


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
    gdrive_mounted = GDRIVE_PERSONAL_PATH.exists() and (
        os.path.ismount(str(GDRIVE_PERSONAL_PATH))
        or os.path.ismount(str(GDRIVE_PERSONAL_PATH.parent))
    )
    drive_used_tb = 0.0
    drive_total_tb = 5.0
    if gdrive_mounted:
        usage = _drive_usage_tb()
        if usage is not None:
            drive_used_tb, drive_total_tb = usage
    return {
        "host": platform.node() or "harrbor-oci",
        "os": platform.system(),
        "uptime_seconds": int(time.time() - _STARTED_AT),
        "cpu_percent": _read_cpu_percent(),
        "memory_used_gb": mem_used_gb,
        "memory_total_gb": mem_total_gb,
        "disk_used_gb": disk_used_gb,
        "disk_total_gb": disk_total_gb,
        "gdrive_mounted": gdrive_mounted,
        "drive_used_tb": drive_used_tb,
        "drive_total_tb": drive_total_tb,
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


# --- Live Encrypted Google Drive Files API ---


@app.get("/api/v1/files/quota", dependencies=[Depends(require_auth)])
def files_quota() -> dict[str, Any]:
    try:
        du = shutil.disk_usage(str(GDRIVE_PERSONAL_PATH))
        return {
            "mounted": True,
            "total_tb": round(du.total / (1024**4), 2),
            "used_tb": round((du.total - du.free) / (1024**4), 3),
            "free_tb": round(du.free / (1024**4), 3),
        }
    except OSError:
        return {"mounted": False, "total_tb": 5.0, "used_tb": 0.0, "free_tb": 5.0}


@app.get("/api/v1/files/list", dependencies=[Depends(require_auth)])
def files_list(path: str = Query(default="/Personal-Harrbor")) -> dict[str, Any]:
    target, read_only, normalized = _resolve_logical_drive_path(path)
    if not target.exists():
        return {"path": normalized, "read_only": read_only, "entries": []}
    if not target.is_dir():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Path is not a directory",
        )
    entries: list[dict[str, Any]] = []
    for child in sorted(
        target.iterdir(), key=lambda p: (not p.is_dir(), p.name.lower())
    ):
        if child.name.startswith(".vault-check") or child.name.startswith(".harrbor-"):
            continue
        try:
            st = child.stat()
        except OSError:
            continue
        is_dir = child.is_dir()
        modified = datetime.fromtimestamp(st.st_mtime, tz=timezone.utc).strftime("%b %d")
        entries.append(
            {
                "id": hashlib.sha1(f"{normalized}/{child.name}".encode()).hexdigest()[:12],
                "name": child.name,
                "parent_path": normalized,
                "kind": _classify_kind(child),
                "size_bytes": 0 if is_dir else st.st_size,
                "size_label": "—" if is_dir else _format_size(st.st_size),
                "modified_label": modified,
                "read_only": read_only,
            }
        )
    return {"path": normalized, "read_only": read_only, "entries": entries}


@app.post("/api/v1/files/mkdir", dependencies=[Depends(require_auth)])
def files_mkdir(payload: dict[str, Any]) -> dict[str, Any]:
    raw_path = str(payload.get("path", "")).strip()
    target, read_only, normalized = _resolve_logical_drive_path(raw_path)
    if read_only:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="/Work-Nextcloud is strictly read-only inside Harrbor",
        )
    target.mkdir(parents=True, exist_ok=True)
    _log_event("files", "INFO", f"Created folder {normalized}.")
    return {"ok": True, "path": normalized}


# --- Photos Index, Upload, Thumbnails & Streaming (Replaces Immich Server) ---


@app.get("/api/v1/photos", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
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


@app.post("/api/v1/photos/register", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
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


@app.post("/api/v1/photos/upload", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
async def upload_photo(
    file: UploadFile = File(...),
    title: str = Form(default=""),
    stack_with_id: str = Form(default=""),
    upscaled_label: str = Form(default="Wonder 4 · 6x"),
    compress_webp: bool = Form(default=True),
) -> dict[str, Any]:
    raw_bytes = await file.read()
    if not raw_bytes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file is empty",
        )
    sha256 = hashlib.sha256(raw_bytes).hexdigest()

    if not stack_with_id:
        with _db_lock:
            conn = _connect()
            try:
                dup = conn.execute(
                    "SELECT id FROM photos WHERE sha256 = ?", (sha256,)
                ).fetchone()
                if dup:
                    return {"ok": True, "duplicate": True, "id": dup["id"]}
            finally:
                conn.close()

    _photos_dir().mkdir(parents=True, exist_ok=True)
    safe_name = _safe_filename(file.filename or "upload.png")
    photo_id = f"ph_{uuid.uuid4().hex[:12]}"
    out_bytes = raw_bytes
    out_ext = Path(safe_name).suffix.lower() or ".webp"
    width, height = 0, 0

    if compress_webp and Image is not None:
        with Image.open(io.BytesIO(raw_bytes)) as img:
            width, height = img.size
            converted = img.convert("RGB") if img.mode not in ("RGB", "RGBA") else img
            buf = io.BytesIO()
            converted.save(buf, format="WEBP", quality=90, method=4)
            out_bytes = buf.getvalue()
            out_ext = ".webp"

    stored_name = f"{photo_id}{out_ext}"
    dest_file = _photos_dir() / stored_name
    dest_file.write_bytes(out_bytes)
    logical_drive_path = f"/Personal-Harrbor/Photos/{stored_name}"

    if stack_with_id:
        with _db_lock:
            conn = _connect()
            try:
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
                    (logical_drive_path, upscaled_label, stack_with_id),
                )
                conn.commit()
                return {
                    "ok": True,
                    "stacked": True,
                    "id": stack_with_id,
                    "drive_path": logical_drive_path,
                    "size_bytes": len(out_bytes),
                }
            finally:
                conn.close()

    thumb_name = f"{photo_id}.webp"
    thumb_file = _thumbs_dir() / thumb_name
    tw, th = _generate_thumbnail(out_bytes, thumb_file)
    if width == 0:
        width, height = tw, th
    logical_thumb_path = f"/Personal-Harrbor/Photos/_thumbs/{thumb_name}"

    display_title = title.strip() or Path(safe_name).stem.replace("_", " ").replace("-", " ")
    with _db_lock:
        conn = _connect()
        try:
            conn.execute(
                """
                INSERT INTO photos (id, title, drive_path, thumb_path, sha256, width, height, size_bytes, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    photo_id,
                    display_title,
                    logical_drive_path,
                    logical_thumb_path,
                    sha256,
                    width,
                    height,
                    len(out_bytes),
                    _utc_now(),
                ),
            )
            conn.commit()
        finally:
            conn.close()
    _log_event("photos", "INFO", f"Uploaded {photo_id} ({_format_size(len(out_bytes))}).")
    return {
        "ok": True,
        "duplicate": False,
        "id": photo_id,
        "title": display_title,
        "drive_path": logical_drive_path,
        "thumb_path": logical_thumb_path,
        "size_bytes": len(out_bytes),
    }


@app.post("/api/v1/photos/scan", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
def scan_photos() -> dict[str, Any]:
    photos_root = _photos_dir()
    if not photos_root.exists():
        return {"ok": True, "added": 0}
    added = 0
    for child in sorted(photos_root.iterdir()):
        if not child.is_file() or child.suffix.lower() not in IMAGE_EXTS:
            continue
        logical = f"/Personal-Harrbor/Photos/{child.name}"
        with _db_lock:
            conn = _connect()
            try:
                if conn.execute(
                    "SELECT id FROM photos WHERE drive_path = ? OR upscaled_drive_path = ?",
                    (logical, logical),
                ).fetchone():
                    continue
            finally:
                conn.close()
        raw = child.read_bytes()
        sha = hashlib.sha256(raw).hexdigest()
        photo_id = f"ph_{uuid.uuid4().hex[:12]}"
        thumb_file = _thumbs_dir() / f"{photo_id}.webp"
        w, h = _generate_thumbnail(raw, thumb_file)
        with _db_lock:
            conn = _connect()
            try:
                conn.execute(
                    """
                    INSERT INTO photos (id, title, drive_path, thumb_path, sha256, width, height, size_bytes, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        photo_id,
                        child.stem,
                        logical,
                        f"/Personal-Harrbor/Photos/_thumbs/{photo_id}.webp",
                        sha,
                        w,
                        h,
                        len(raw),
                        _utc_now(),
                    ),
                )
                conn.commit()
                added += 1
            finally:
                conn.close()
    return {"ok": True, "added": added}


@app.get("/api/v1/photos/{photo_id}/thumb", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
def get_photo_thumb(photo_id: str) -> FileResponse:
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT thumb_path, drive_path FROM photos WHERE id = ?", (photo_id,)
            ).fetchone()
        finally:
            conn.close()
    if not row:
        raise HTTPException(status_code=404, detail="Photo not found")
    for candidate in (row["thumb_path"], row["drive_path"]):
        if not candidate:
            continue
        target, _, _ = _resolve_logical_drive_path(candidate)
        if target.exists() and target.is_file():
            return FileResponse(target)
    raise HTTPException(status_code=404, detail="Thumbnail file missing")


@app.get("/api/v1/photos/{photo_id}/file", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
def get_photo_file(
    photo_id: str,
    variant: str = Query(default="original"),
) -> FileResponse:
    with _db_lock:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT drive_path, upscaled_drive_path FROM photos WHERE id = ?",
                (photo_id,),
            ).fetchone()
        finally:
            conn.close()
    if not row:
        raise HTTPException(status_code=404, detail="Photo not found")
    logical = (
        row["upscaled_drive_path"]
        if variant == "upscaled" and row["upscaled_drive_path"]
        else row["drive_path"]
    )
    target, _, _ = _resolve_logical_drive_path(logical)
    if target.exists() and target.is_file():
        return FileResponse(target)
    raise HTTPException(status_code=404, detail="Image file missing")


@app.delete("/api/v1/photos/{photo_id}", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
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


@app.get("/api/v1/fotosuper/jobs", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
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


@app.post("/api/v1/fotosuper/jobs", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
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


@app.patch("/api/v1/fotosuper/jobs/{job_id}", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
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


@app.post("/api/v1/fotosuper/jobs/clear-completed", dependencies=[Depends(require_auth), Depends(require_legacy_media)])
def clear_completed_foto_jobs() -> dict[str, Any]:
    with _db_lock:
        conn = _connect()
        try:
            cur = conn.execute("DELETE FROM foto_jobs WHERE status = 'completed'")
            conn.commit()
            return {"ok": True, "removed": cur.rowcount}
        finally:
            conn.close()


# --- Look Media: Wallpapers & Dynamic Brand Accent ---


def _extract_brand_hue(image_path: Path) -> str:
    """Computes Umbrel-style brand hex (dominant saturated hue at S=100%, L=25%)."""
    key = str(image_path)
    try:
        mtime = image_path.stat().st_mtime
    except OSError:
        return "#007780"
    cached = _accent_cache.get(key)
    if cached and cached[0] == mtime:
        return cached[1]
    if Image is None:
        return "#007780"
    try:
        with Image.open(image_path) as img:
            rgb = img.convert("RGB").resize((32, 32))
            pixels = list(rgb.get_flattened_data()) if hasattr(rgb, "get_flattened_data") else list(rgb.getdata())
        # Bucket saturated pixels into 24 hue bins (15 deg each) weighted by saturation.
        buckets = [0.0] * 24
        for r, g, b in pixels:
            h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
            if s < 0.25 or v < 0.15:
                continue
            idx = int(h * 24) % 24
            buckets[idx] += s * v
        best_score = max(buckets)
        if best_score <= 0.0:
            hex_color = "#007780"
        else:
            best_idx = buckets.index(best_score)
            hue = (best_idx + 0.5) / 24.0
            rr, gg, bb = colorsys.hls_to_rgb(hue, 0.25, 1.0)
            hex_color = f"#{int(rr * 255):02X}{int(gg * 255):02X}{int(bb * 255):02X}"
    except Exception:
        hex_color = "#007780"
    _accent_cache[key] = (mtime, hex_color)
    return hex_color


def _human_wallpaper_name(filename: str) -> str:
    stem = Path(filename).stem
    for suffix in ("-1600", "-sd", "-thumb"):
        if stem.endswith(suffix):
            stem = stem[: -len(suffix)]
    # Pictures from the old dashboard are numbered and end in a two-letter code.
    numbered = re.fullmatch(r"\d{2}-(.+?)(?:-[a-z0-9]{2})?", stem)
    if numbered:
        stem = numbered.group(1)
    stem = stem.replace("_", " ").replace("-", " ").strip()
    if stem.isdigit():
        return f"Umbrel {int(stem):02d}"
    return " ".join(part.capitalize() for part in stem.split()) or filename


def _safe_wallpaper_path(group: str, filename: str) -> Path:
    if group not in WALLPAPER_GROUPS:
        raise HTTPException(status_code=400, detail="Invalid wallpaper group")
    if (
        not filename
        or "/" in filename
        or "\\" in filename
        or ".." in filename
        or filename.startswith(".")
    ):
        raise HTTPException(status_code=400, detail="Invalid filename")
    base = (WALLPAPERS_ROOT / group).resolve()
    target = (base / filename).resolve()
    if base not in target.parents:
        raise HTTPException(status_code=400, detail="Path escapes wallpaper root")
    return target


def _wallpaper_stem(path: Path) -> str:
    """Name shared by a picture and the smaller copies made from it."""
    return path.stem.removesuffix("-1600").removesuffix("-thumb")


@app.get("/api/v1/look/wallpapers", dependencies=[Depends(require_auth)])
def list_look_wallpapers() -> dict[str, Any]:
    items: list[dict[str, Any]] = []
    for group in WALLPAPER_GROUPS:
        folder = WALLPAPERS_ROOT / group
        if not folder.exists() or not folder.is_dir():
            continue
        # A picture may sit beside smaller copies of itself. They count as one
        # wallpaper, shown in the best quality there is.
        families: dict[str, list[Path]] = {}
        for p in sorted(folder.iterdir(), key=lambda p: p.name.lower()):
            if p.is_file() and p.suffix.lower() in IMAGE_EXTS:
                families.setdefault(_wallpaper_stem(p).lower(), []).append(p)
        for members in families.values():
            pictures = [p for p in members if not p.stem.endswith("-thumb")]
            if not pictures:
                continue
            best = max(
                pictures,
                key=lambda p: (not p.stem.endswith("-1600"), p.stat().st_size),
            )
            thumb = next((p for p in members if p.stem.endswith("-thumb")), None)
            items.append(
                {
                    "id": f"{group}/{best.name}",
                    "group": group,
                    "name": _human_wallpaper_name(best.name),
                    "url": f"/api/v1/look/wallpapers/{group}/{best.name}",
                    "thumb_url": f"/api/v1/look/wallpapers/{group}/{best.name}/thumb",
                    "accent_hex": _extract_brand_hue(thumb or best),
                    "size_bytes": best.stat().st_size,
                    # Everything to remove when this wallpaper is deleted.
                    "paths": [
                        f"/Personal-Harrbor/Harrbor/Wallpapers/{group}/{p.name}"
                        for p in members
                    ],
                }
            )
    return {"wallpapers": items}


@app.get(
    "/api/v1/look/wallpapers/{group}/{filename}/thumb",
    dependencies=[Depends(require_auth)],
)
def get_look_wallpaper_thumb(group: str, filename: str) -> FileResponse:
    """A 640 px preview for the gallery, made once and kept on the server disk."""
    target = _safe_wallpaper_path(group, filename)
    if not target.is_file():
        raise HTTPException(status_code=404, detail="Wallpaper not found")
    if Image is None:
        return FileResponse(target)
    stat = target.stat()
    key = hashlib.sha256(
        f"{group}/{filename}:{stat.st_size}:{int(stat.st_mtime)}".encode()
    ).hexdigest()[:24]
    folder = DB_FILE.parent / "wallpaper-thumbs"
    folder.mkdir(parents=True, exist_ok=True)
    thumb = folder / f"{key}.jpg"
    if not thumb.exists():
        try:
            with Image.open(target) as img:
                img.draft("RGB", (1280, 1280))
                small = img.convert("RGB")
                small.thumbnail((640, 640))
                tmp = folder / f"{key}-{uuid.uuid4().hex[:6]}.part"
                small.save(tmp, format="JPEG", quality=84)
                tmp.replace(thumb)
        except OSError:
            return FileResponse(target)
    return FileResponse(thumb, headers={"Cache-Control": "private, max-age=604800"})


@app.get("/api/v1/look/wallpapers/{group}/{filename}", dependencies=[Depends(require_auth)])
def get_look_wallpaper(group: str, filename: str) -> FileResponse:
    target = _safe_wallpaper_path(group, filename)
    if not target.exists() or not target.is_file():
        raise HTTPException(status_code=404, detail="Wallpaper not found")
    return FileResponse(target, headers={"Cache-Control": "private, max-age=86400"})


@app.post("/api/v1/look/wallpapers/upload", dependencies=[Depends(require_auth)])
async def upload_look_wallpaper(file: UploadFile = File(...)) -> dict[str, Any]:
    raw_name = Path(file.filename or "wallpaper.jpg").name
    ext = Path(raw_name).suffix.lower()
    if ext not in IMAGE_EXTS:
        raise HTTPException(status_code=400, detail="Unsupported image format")
    safe_stem = "".join(c if c.isalnum() or c in "-_" else "-" for c in Path(raw_name).stem).strip("-")
    if not safe_stem:
        safe_stem = f"wallpaper-{uuid.uuid4().hex[:6]}"
    safe_name = f"{safe_stem}{ext}"
    folder = WALLPAPERS_ROOT / "yours"
    folder.mkdir(parents=True, exist_ok=True)
    target = _safe_wallpaper_path("yours", safe_name)
    raw = await file.read()
    target.write_bytes(raw)
    accent = _extract_brand_hue(target)
    _log_event("look", "INFO", f"Uploaded wallpaper yours/{safe_name} ({len(raw)} bytes).")
    return {
        "ok": True,
        "id": f"yours/{safe_name}",
        "group": "yours",
        "name": _human_wallpaper_name(safe_name),
        "url": f"/api/v1/look/wallpapers/yours/{safe_name}",
        "thumb_url": f"/api/v1/look/wallpapers/yours/{safe_name}",
        "accent_hex": accent,
        "size_bytes": len(raw),
    }


# --- Provider-Neutral Encrypted Backups (restic) ---


def _read_json_file(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


@app.get("/api/v1/backups/status", dependencies=[Depends(require_auth)])
def get_backups_status() -> dict[str, Any]:
    status_data = _read_json_file(BACKUP_STATUS_FILE)
    policy_data = _read_json_file(BACKUP_POLICY_FILE)

    target_name = str(
        policy_data.get("target_name")
        or status_data.get("target_name")
        or "Hetzner Storage Box"
    ).strip()
    provider_type = str(
        policy_data.get("provider_type")
        or status_data.get("provider_type")
        or "sftp"
    ).strip().lower()
    if provider_type not in BACKUP_PROVIDER_TYPES:
        provider_type = "sftp"
    schedule = str(
        policy_data.get("schedule")
        or status_data.get("schedule")
        or "Daily 03:00 UTC"
    ).strip()

    status_ret = status_data.get("retention") if isinstance(status_data.get("retention"), dict) else {}
    retention = {
        "daily": int(policy_data.get("keep_daily") or status_ret.get("daily") or 7),
        "weekly": int(policy_data.get("keep_weekly") or status_ret.get("weekly") or 4),
        "monthly": int(policy_data.get("keep_monthly") or status_ret.get("monthly") or 6),
    }

    snapshots = status_data.get("snapshots") if isinstance(status_data.get("snapshots"), list) else []
    included = status_data.get("included_items") if isinstance(status_data.get("included_items"), list) else [
        "harrbor.db (SQLite)",
        "nextcloud.sql (MariaDB)",
        "service .env configs",
    ]

    return {
        "configured": bool(status_data.get("configured", False)),
        "target_name": target_name,
        "provider_type": provider_type,
        "repository_masked": str(status_data.get("repository_masked") or ""),
        "encryption": str(status_data.get("encryption") or "restic AES-256"),
        "schedule": schedule,
        "retention": retention,
        "last_run_at": str(status_data.get("last_run_at") or ""),
        "last_status": str(status_data.get("last_status") or "never"),
        "last_error": status_data.get("last_error"),
        "last_duration_seconds": float(status_data.get("last_duration_seconds") or 0.0),
        "included_items": included,
        "snapshots": snapshots,
        "pending_run": BACKUP_TRIGGER_FILE.exists(),
        "restore_command_template": "/opt/harrbor/backups/restore-backup.sh <snapshot_id>",
    }


@app.put("/api/v1/backups/config", dependencies=[Depends(require_auth)])
def update_backups_config(payload: dict[str, Any]) -> dict[str, Any]:
    target_name = str(payload.get("target_name") or "").strip()[:80]
    if not target_name:
        raise HTTPException(status_code=400, detail="target_name is required")

    provider_type = str(payload.get("provider_type") or "").strip().lower()
    if provider_type not in BACKUP_PROVIDER_TYPES:
        raise HTTPException(
            status_code=400,
            detail=f"provider_type must be one of: {', '.join(BACKUP_PROVIDER_TYPES)}",
        )

    schedule = str(payload.get("schedule") or "Daily 03:00 UTC").strip()[:80]

    def _validate_retention(key: str, default: int) -> int:
        raw = payload.get(key, default)
        try:
            val = int(raw)
        except (TypeError, ValueError):
            raise HTTPException(status_code=400, detail=f"{key} must be an integer")
        if val < 1 or val > 365:
            raise HTTPException(status_code=400, detail=f"{key} must be between 1 and 365")
        return val

    keep_daily = _validate_retention("keep_daily", 7)
    keep_weekly = _validate_retention("keep_weekly", 4)
    keep_monthly = _validate_retention("keep_monthly", 6)

    policy = {
        "target_name": target_name,
        "provider_type": provider_type,
        "schedule": schedule,
        "keep_daily": keep_daily,
        "keep_weekly": keep_weekly,
        "keep_monthly": keep_monthly,
        "updated_at": _utc_now(),
    }
    BACKUP_POLICY_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = BACKUP_POLICY_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(policy, indent=2), encoding="utf-8")
    tmp.replace(BACKUP_POLICY_FILE)

    _log_event(
        "backups",
        "INFO",
        f"Updated backup target '{target_name}' ({provider_type}), retention {keep_daily}d/{keep_weekly}w/{keep_monthly}m.",
    )
    return {"ok": True, "policy": policy}


@app.post("/api/v1/backups/run", dependencies=[Depends(require_auth)])
def trigger_backup_run() -> dict[str, Any]:
    requested_at = _utc_now()
    BACKUP_TRIGGER_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = BACKUP_TRIGGER_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps({"requested_at": requested_at}), encoding="utf-8")
    tmp.replace(BACKUP_TRIGGER_FILE)
    _log_event("backups", "INFO", "Manual backup requested.")
    return {"ok": True, "queued": True, "requested_at": requested_at}


# --- Files: streaming, uploads, operations, trash, search, previews ---

from files_api import FilesConfig, create_files_router  # noqa: E402

files_router, files_index = create_files_router(
    FilesConfig(
        resolve=_resolve_logical_drive_path,
        require_auth=require_auth,
        log_event=_log_event,
        personal_root=GDRIVE_PERSONAL_PATH,
        work_root=GDRIVE_WORK_PATH,
        data_dir=DB_FILE.parent,
        gotenberg_url=os.environ.get("HARRBOR_GOTENBERG_URL", ""),
        index_interval_hours=float(os.environ.get("HARRBOR_INDEX_INTERVAL_HOURS", "6")),
        index_enabled=os.environ.get("HARRBOR_INDEX_DISABLED", "0") != "1",
    )
)
app.include_router(files_router)


# --- Server apps: Runtipi ---

from server_apps import RuntipiClient, ServerAppsConfig, create_server_apps_router  # noqa: E402

_server_apps = ServerAppsConfig(
    require_auth=require_auth,
    log_event=_log_event,
    data_dir=DB_FILE.parent,
    base_url=os.environ.get("HARRBOR_RUNTIPI_URL", "http://runtipi:3000"),
    domain=os.environ.get("HARRBOR_APPS_DOMAIN", "harrbor.com"),
)
_server_apps_router = create_server_apps_router(_server_apps)
app.include_router(_server_apps_router)

from news import NewsConfig, create_news_router  # noqa: E402

app.include_router(
    create_news_router(NewsConfig(require_auth=require_auth, installed_apps=_server_apps_router.installed))
)

from upscale import UpscaleConfig, create_upscale_router  # noqa: E402

app.include_router(create_upscale_router(UpscaleConfig(require_auth=require_auth)))

# --- One sign-in for the server apps ---

from oidc import ImmichSignIn, create_oidc_router  # noqa: E402
from sign_in import SignIn, SignInConfig, create_sign_in_router  # noqa: E402

sign_in = SignIn(
    SignInConfig(
        connect=_connect,
        lock=_db_lock,
        hash_token=_hash_token,
        auth_row=_get_auth_row,
        verify_password=_verify_password,
        check_code=lambda row, code: _check_second_factor(row, code)[0],
        client_ip=_client_ip,
        rate_check=_check_login_rate_limit,
        rate_fail=_record_login_failure,
        log_event=_log_event,
        require_auth=require_auth,
        runtipi=RuntipiClient(_server_apps),
        data_dir=DB_FILE.parent,
        public_url=os.environ.get("HARRBOR_PUBLIC_URL", "https://api.harrbor.com"),
        domain=_server_apps.domain,
    )
)
immich_sign_in = ImmichSignIn(
    sign_in, internal_url=os.environ.get("HARRBOR_IMMICH_URL", "http://immich_migrated-immich-1:2283")
)
app.include_router(create_sign_in_router(sign_in, immich_sign_in))
app.include_router(create_oidc_router(immich_sign_in))

# --- Pictures shared from the phone ---

from share import ShareConfig, create_share_router  # noqa: E402

app.include_router(
    create_share_router(
        ShareConfig(
            require_auth=require_auth,
            log_event=_log_event,
            foto_scale_url=os.environ.get("HARRBOR_FOTO_SCALE_URL", "http://foto-scale_harrbor-foto-scale-1:8765"),
        )
    )
)

# --- Photos ---


from photos import ImmichLibrary, PhotosConfig, create_photos_router  # noqa: E402

from automation import AutomationConfig, create_automation_router  # noqa: E402

_pictures = ImmichLibrary(
    url=os.environ.get("HARRBOR_IMMICH_URL", "http://immich_migrated-immich-1:2283"),
    sign_in=immich_sign_in.own_session,
    session_file=sign_in.config.data_dir / "immich_session",
)
app.include_router(
    create_photos_router(
        PhotosConfig(
            require_auth=require_auth,
            library=_pictures,
            cache_dir=sign_in.config.data_dir / "photos",
            ahead_every=float(os.environ.get("HARRBOR_PHOTOS_AHEAD", "0")),
        )
    )
)
app.include_router(
    create_automation_router(
        AutomationConfig(
            require_auth=require_auth,
            library=_pictures,
            file=sign_in.config.data_dir / "automation.json",
            worker_url=os.environ.get("HARRBOR_FOTO_SCALE_URL", "http://foto-scale_harrbor-foto-scale-1:8765"),
            every=60 if os.environ.get("HARRBOR_PHOTOS_AHEAD") else 0,
        )
    )
)

# --- What Harrbor adds to other apps ---

from features import FeaturesConfig, create_features_router  # noqa: E402

app.include_router(create_features_router(FeaturesConfig(require_auth=require_auth, log_event=_log_event)))

# --- Messages from server apps ---

from notices import NoticesConfig, create_notices_router  # noqa: E402

app.include_router(create_notices_router(NoticesConfig(require_auth=require_auth)))

# --- Scoped Remote Access (harrbor-mcp) Control Bridge ---


def _mcp_ctl_call(payload: dict[str, Any], *, timeout: float = 10.0) -> dict[str, Any]:
    if not hasattr(socket, "AF_UNIX"):
        raise HTTPException(status_code=503, detail="MCP control bridge is unavailable on host.")
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(timeout)
            sock.connect(str(MCP_CTL_SOCKET))
            sock.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
            chunks: list[bytes] = []
            total = 0
            while total < 1024 * 1024:
                chunk = sock.recv(65536)
                if not chunk:
                    break
                chunks.append(chunk)
                total += len(chunk)
                if b"\n" in chunk:
                    break
        raw = b"".join(chunks).split(b"\n", 1)[0].decode("utf-8", errors="replace").strip()
        if not raw:
            raise HTTPException(status_code=502, detail="Empty response from MCP control bridge.")
        data = json.loads(raw)
        if not isinstance(data, dict):
            raise HTTPException(status_code=502, detail="Invalid response from MCP control bridge.")
        if data.get("ok") is False:
            raise HTTPException(status_code=400, detail=str(data.get("error", "MCP control error.")))
        return data
    except (FileNotFoundError, ConnectionRefusedError, OSError):
        raise HTTPException(status_code=503, detail="MCP control bridge is unavailable on host.")
    except json.JSONDecodeError:
        raise HTTPException(status_code=502, detail="Malformed response from MCP control bridge.")


@app.get("/api/v1/mcp/status", dependencies=[Depends(require_auth)])
def get_mcp_status() -> dict[str, Any]:
    try:
        return _mcp_ctl_call({"action": "status"})
    except HTTPException as exc:
        if exc.status_code != 503:
            raise
        return {
            "ok": True,
            "available": False,
            "service_active": False,
            "service_state": "unavailable",
            "sub_state": "unknown",
            "started_at": "",
            "pid": 0,
            "connector_url": MCP_PUBLIC_URL,
            "auth_configured": False,
            "registered_clients": 0,
            "active_access_tokens": 0,
            "active_refresh_tokens": 0,
            "active_connection_tokens": 0,
            "connection_tokens": [],
            "recent_audit": [],
        }


@app.post("/api/v1/mcp/start", dependencies=[Depends(require_auth)])
def start_mcp() -> dict[str, Any]:
    data = _mcp_ctl_call({"action": "start"}, timeout=20.0)
    _log_event("mcp", "INFO", "Started harrbor-mcp service.")
    return data


@app.post("/api/v1/mcp/stop", dependencies=[Depends(require_auth)])
def stop_mcp() -> dict[str, Any]:
    data = _mcp_ctl_call({"action": "stop"}, timeout=20.0)
    _log_event("mcp", "WARN", "Stopped harrbor-mcp service (kill switch).")
    return data


@app.post("/api/v1/mcp/revoke-all", dependencies=[Depends(require_auth)])
def revoke_all_mcp_tokens() -> dict[str, Any]:
    data = _mcp_ctl_call({"action": "revoke_all"})
    _log_event("mcp", "WARN", "Revoked all MCP tokens.")
    return data


@app.post("/api/v1/mcp/tokens", dependencies=[Depends(require_auth)])
def create_mcp_token(payload: dict[str, Any]) -> dict[str, Any]:
    label = str(payload.get("label") or "Connection token").strip()[:60] or "Connection token"
    raw_ttl = payload.get("ttl_hours", 24)
    if isinstance(raw_ttl, bool):
        raise HTTPException(status_code=400, detail="ttl_hours must be an integer between 1 and 720")
    try:
        ttl_hours = int(raw_ttl)
    except (TypeError, ValueError):
        raise HTTPException(status_code=400, detail="ttl_hours must be an integer between 1 and 720")
    if ttl_hours < 1 or ttl_hours > 720:
        raise HTTPException(status_code=400, detail="ttl_hours must be between 1 and 720")
    data = _mcp_ctl_call({"action": "create_token", "label": label, "ttl_hours": ttl_hours})
    _log_event("mcp", "INFO", f"Generated MCP connection token '{label}' ({ttl_hours}h).")
    return data


@app.delete("/api/v1/mcp/tokens/{token_id}", dependencies=[Depends(require_auth)])
def revoke_mcp_token(token_id: str) -> dict[str, Any]:
    cleaned = token_id.strip()
    if not cleaned or len(cleaned) > 32 or not all(ch.isalnum() or ch in "_-" for ch in cleaned):
        raise HTTPException(status_code=400, detail="Invalid token_id")
    data = _mcp_ctl_call({"action": "revoke_token", "token_id": cleaned})
    _log_event("mcp", "INFO", f"Revoked MCP connection token {cleaned}.")
    return data
