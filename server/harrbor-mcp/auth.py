"""OAuth 2.1 + PKCE + Dynamic Client Registration provider for Harrbor MCP.

Uses the official MCP Python SDK (`mcp.server.auth.provider.OAuthAuthorizationServerProvider`)
backed by SQLite (WAL mode). Single user: password (`scrypt`) + 6-digit TOTP (`pyotp`).
Access tokens expire after 1 hour; refresh tokens expire after 30 days.
All tokens and authorization codes are stored exclusively as SHA-256 hashes.
The TOTP secret is encrypted at rest using Fernet derived from HARRBOR_MCP_MASTER_KEY.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import html
import json
import os
import secrets
import sqlite3
import threading
import time
from pathlib import Path
from typing import Any

import pyotp
from cryptography.fernet import Fernet, InvalidToken
from mcp.server.auth.provider import (
    AccessToken,
    AuthorizationCode,
    AuthorizationParams,
    AuthorizeError,
    OAuthAuthorizationServerProvider,
    RefreshToken,
    TokenError,
    construct_redirect_uri,
)
from mcp.shared.auth import OAuthClientInformationFull, OAuthToken
from pydantic import AnyUrl

ACCESS_TOKEN_TTL_SECONDS = 3600  # 1 hour
REFRESH_TOKEN_TTL_SECONDS = 30 * 24 * 3600  # 30 days
AUTH_CODE_TTL_SECONDS = 300  # 5 minutes
PENDING_AUTH_TTL_SECONDS = 600  # 10 minutes
TRANSFER_TOKEN_TTL_SECONDS = 900  # 15 minutes
DEFAULT_SCOPES = ["mcp"]


def _hash_token(raw: str) -> str:
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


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
        actual = hashlib.scrypt(
            password.encode("utf-8"),
            salt=salt,
            n=16384,
            r=8,
            p=1,
            dklen=len(expected),
        )
        return hmac.compare_digest(actual, expected)
    except Exception:
        return False


def _derive_fernet(master_key: str) -> Fernet:
    key_bytes = hashlib.sha256(master_key.encode("utf-8")).digest()
    return Fernet(base64.urlsafe_b64encode(key_bytes))


class HarrborOAuthProvider(
    OAuthAuthorizationServerProvider[AuthorizationCode, RefreshToken, AccessToken]
):
    """SQLite-backed single-user OAuth 2.1 provider for Harrbor MCP."""

    def __init__(
        self,
        db_path: Path,
        public_url: str,
        master_key: str,
        *,
        access_token_ttl: int = ACCESS_TOKEN_TTL_SECONDS,
        refresh_token_ttl: int = REFRESH_TOKEN_TTL_SECONDS,
        transfer_token_ttl: int = TRANSFER_TOKEN_TTL_SECONDS,
    ) -> None:
        if not master_key or len(master_key) < 16:
            raise ValueError("HARRBOR_MCP_MASTER_KEY must be at least 16 characters.")
        self.db_path = Path(db_path)
        self.public_url = public_url.rstrip("/")
        self._fernet = _derive_fernet(master_key)
        self.access_token_ttl = access_token_ttl
        self.refresh_token_ttl = refresh_token_ttl
        self.transfer_token_ttl = transfer_token_ttl
        self._lock = threading.Lock()
        self._login_failures_by_ip: dict[str, list[float]] = {}
        self.init_db()

    def _connect(self) -> sqlite3.Connection:
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        conn = sqlite3.connect(str(self.db_path), check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL;")
        return conn

    def init_db(self) -> None:
        with self._lock:
            conn = self._connect()
            try:
                conn.executescript(
                    """
                    CREATE TABLE IF NOT EXISTS auth_user (
                        id INTEGER PRIMARY KEY CHECK (id = 1),
                        password_hash TEXT NOT NULL,
                        totp_secret_enc TEXT NOT NULL,
                        updated_at REAL NOT NULL
                    );
                    CREATE TABLE IF NOT EXISTS oauth_clients (
                        client_id TEXT PRIMARY KEY,
                        client_info_json TEXT NOT NULL,
                        created_at REAL NOT NULL
                    );
                    CREATE TABLE IF NOT EXISTS pending_auth (
                        login_id TEXT PRIMARY KEY,
                        client_id TEXT NOT NULL,
                        params_json TEXT NOT NULL,
                        expires_at REAL NOT NULL
                    );
                    CREATE TABLE IF NOT EXISTS auth_codes (
                        code_hash TEXT PRIMARY KEY,
                        client_id TEXT NOT NULL,
                        redirect_uri TEXT NOT NULL,
                        redirect_uri_provided_explicitly INTEGER NOT NULL,
                        code_challenge TEXT NOT NULL,
                        scopes_json TEXT NOT NULL,
                        resource TEXT,
                        expires_at REAL NOT NULL,
                        used INTEGER NOT NULL DEFAULT 0
                    );
                    CREATE TABLE IF NOT EXISTS access_tokens (
                        token_hash TEXT PRIMARY KEY,
                        client_id TEXT NOT NULL,
                        scopes_json TEXT NOT NULL,
                        resource TEXT,
                        expires_at INTEGER NOT NULL,
                        revoked INTEGER NOT NULL DEFAULT 0
                    );
                    CREATE TABLE IF NOT EXISTS refresh_tokens (
                        token_hash TEXT PRIMARY KEY,
                        client_id TEXT NOT NULL,
                        scopes_json TEXT NOT NULL,
                        resource TEXT,
                        expires_at INTEGER NOT NULL,
                        revoked INTEGER NOT NULL DEFAULT 0
                    );
                    CREATE TABLE IF NOT EXISTS transfer_tokens (
                        token_hash TEXT PRIMARY KEY,
                        action TEXT NOT NULL,
                        file_path TEXT NOT NULL,
                        expires_at REAL NOT NULL,
                        used INTEGER NOT NULL DEFAULT 0
                    );
                    CREATE TABLE IF NOT EXISTS connection_tokens (
                        id TEXT PRIMARY KEY,
                        token_hash TEXT NOT NULL UNIQUE,
                        label TEXT NOT NULL,
                        created_at INTEGER NOT NULL,
                        expires_at INTEGER NOT NULL,
                        revoked INTEGER NOT NULL DEFAULT 0
                    );
                    """
                )
                conn.commit()
            finally:
                conn.close()

    # --- Single-user password + TOTP helpers ---

    def is_auth_configured(self) -> bool:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute("SELECT id FROM auth_user WHERE id = 1").fetchone()
                return row is not None
            finally:
                conn.close()

    def set_credentials(self, password: str, totp_secret: str) -> None:
        if len(password) < 8:
            raise ValueError("Password must be at least 8 characters.")
        if not totp_secret or len(totp_secret) < 16:
            raise ValueError("Invalid TOTP secret.")
        pw_hash = _hash_password(password)
        enc_secret = self._fernet.encrypt(totp_secret.encode("utf-8")).decode("ascii")
        with self._lock:
            conn = self._connect()
            try:
                conn.execute(
                    """
                    INSERT INTO auth_user (id, password_hash, totp_secret_enc, updated_at)
                    VALUES (1, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        password_hash = excluded.password_hash,
                        totp_secret_enc = excluded.totp_secret_enc,
                        updated_at = excluded.updated_at
                    """,
                    (pw_hash, enc_secret, time.time()),
                )
                conn.commit()
            finally:
                conn.close()

    def verify_credentials(self, password: str, totp_code: str) -> bool:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT password_hash, totp_secret_enc FROM auth_user WHERE id = 1"
                ).fetchone()
            finally:
                conn.close()
        if row is None:
            return False
        if not _verify_password(password, row["password_hash"]):
            return False
        try:
            secret = self._fernet.decrypt(row["totp_secret_enc"].encode("ascii")).decode("utf-8")
        except (InvalidToken, ValueError):
            return False
        cleaned = "".join(ch for ch in str(totp_code) if ch.isdigit())
        if len(cleaned) != 6:
            return False
        totp = pyotp.TOTP(secret)
        return bool(totp.verify(cleaned, valid_window=1))

    def check_rate_limit(self, ip: str) -> bool:
        now = time.time()
        cutoff = now - 60.0
        bucket = [ts for ts in self._login_failures_by_ip.get(ip, []) if ts >= cutoff]
        if bucket:
            self._login_failures_by_ip[ip] = bucket
        else:
            self._login_failures_by_ip.pop(ip, None)
        return len(bucket) < 10

    def record_login_failure(self, ip: str) -> None:
        now = time.time()
        cutoff = now - 60.0
        bucket = [ts for ts in self._login_failures_by_ip.get(ip, []) if ts >= cutoff]
        bucket.append(now)
        self._login_failures_by_ip[ip] = bucket

    # --- OAuthAuthorizationServerProvider implementation ---

    async def get_client(self, client_id: str) -> OAuthClientInformationFull | None:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT client_info_json FROM oauth_clients WHERE client_id = ?",
                    (client_id,),
                ).fetchone()
            finally:
                conn.close()
        if row is None:
            return None
        return OAuthClientInformationFull.model_validate_json(row["client_info_json"])

    async def register_client(self, client_info: OAuthClientInformationFull) -> None:
        if not client_info.client_id:
            raise ValueError("client_id is required")
        with self._lock:
            conn = self._connect()
            try:
                conn.execute(
                    """
                    INSERT INTO oauth_clients (client_id, client_info_json, created_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(client_id) DO UPDATE SET
                        client_info_json = excluded.client_info_json
                    """,
                    (client_info.client_id, client_info.model_dump_json(), time.time()),
                )
                conn.commit()
            finally:
                conn.close()

    async def authorize(
        self,
        client: OAuthClientInformationFull,
        params: AuthorizationParams,
    ) -> str:
        if not self.is_auth_configured():
            raise AuthorizeError(
                error="server_error",
                error_description="Harrbor MCP login is not configured yet. Run cli.py setup-auth on the server.",
            )
        login_id = f"lgn_{secrets.token_urlsafe(24)}"
        payload = {
            "state": params.state,
            "scopes": list(params.scopes) if params.scopes else list(DEFAULT_SCOPES),
            "code_challenge": params.code_challenge,
            "redirect_uri": str(params.redirect_uri),
            "redirect_uri_provided_explicitly": bool(params.redirect_uri_provided_explicitly),
            "resource": params.resource,
        }
        with self._lock:
            conn = self._connect()
            try:
                conn.execute("DELETE FROM pending_auth WHERE expires_at < ?", (time.time(),))
                conn.execute(
                    "INSERT INTO pending_auth (login_id, client_id, params_json, expires_at) VALUES (?, ?, ?, ?)",
                    (login_id, client.client_id, json.dumps(payload), time.time() + PENDING_AUTH_TTL_SECONDS),
                )
                conn.commit()
            finally:
                conn.close()
        return f"{self.public_url}/login?id={login_id}"

    def get_pending_auth(self, login_id: str) -> tuple[str, dict[str, Any]] | None:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT client_id, params_json, expires_at FROM pending_auth WHERE login_id = ?",
                    (login_id,),
                ).fetchone()
            finally:
                conn.close()
        if row is None or float(row["expires_at"]) < time.time():
            return None
        return str(row["client_id"]), json.loads(row["params_json"])

    def complete_pending_auth(self, login_id: str) -> str | None:
        """Consume a pending login and issue a single-use OAuth authorization code redirect."""
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT client_id, params_json, expires_at FROM pending_auth WHERE login_id = ?",
                    (login_id,),
                ).fetchone()
                if row is None or float(row["expires_at"]) < time.time():
                    return None
                conn.execute("DELETE FROM pending_auth WHERE login_id = ?", (login_id,))
                params = json.loads(row["params_json"])
                raw_code = f"hbr_code_{secrets.token_urlsafe(32)}"
                conn.execute(
                    """
                    INSERT INTO auth_codes (
                        code_hash, client_id, redirect_uri,
                        redirect_uri_provided_explicitly, code_challenge,
                        scopes_json, resource, expires_at, used
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
                    """,
                    (
                        _hash_token(raw_code),
                        str(row["client_id"]),
                        params["redirect_uri"],
                        1 if params.get("redirect_uri_provided_explicitly") else 0,
                        params["code_challenge"],
                        json.dumps(params.get("scopes") or DEFAULT_SCOPES),
                        params.get("resource"),
                        time.time() + AUTH_CODE_TTL_SECONDS,
                    ),
                )
                conn.commit()
            finally:
                conn.close()
        return construct_redirect_uri(
            params["redirect_uri"],
            code=raw_code,
            state=params.get("state"),
        )

    async def load_authorization_code(
        self,
        client: OAuthClientInformationFull,
        authorization_code: str,
    ) -> AuthorizationCode | None:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    """
                    SELECT * FROM auth_codes
                    WHERE code_hash = ? AND client_id = ? AND used = 0
                    """,
                    (_hash_token(authorization_code), client.client_id),
                ).fetchone()
            finally:
                conn.close()
        if row is None or float(row["expires_at"]) < time.time():
            return None
        return AuthorizationCode(
            code=authorization_code,
            scopes=json.loads(row["scopes_json"]),
            expires_at=float(row["expires_at"]),
            client_id=str(row["client_id"]),
            code_challenge=str(row["code_challenge"]),
            redirect_uri=AnyUrl(str(row["redirect_uri"])),
            redirect_uri_provided_explicitly=bool(row["redirect_uri_provided_explicitly"]),
            resource=row["resource"],
            subject="owner",
        )

    def _mint_tokens(
        self,
        conn: sqlite3.Connection,
        client_id: str,
        scopes: list[str],
        resource: str | None,
    ) -> OAuthToken:
        now = int(time.time())
        access_raw = f"hbr_at_{secrets.token_urlsafe(32)}"
        refresh_raw = f"hbr_rt_{secrets.token_urlsafe(32)}"
        access_exp = now + self.access_token_ttl
        refresh_exp = now + self.refresh_token_ttl
        scopes_json = json.dumps(scopes)
        conn.execute(
            """
            INSERT INTO access_tokens (token_hash, client_id, scopes_json, resource, expires_at, revoked)
            VALUES (?, ?, ?, ?, ?, 0)
            """,
            (_hash_token(access_raw), client_id, scopes_json, resource, access_exp),
        )
        conn.execute(
            """
            INSERT INTO refresh_tokens (token_hash, client_id, scopes_json, resource, expires_at, revoked)
            VALUES (?, ?, ?, ?, ?, 0)
            """,
            (_hash_token(refresh_raw), client_id, scopes_json, resource, refresh_exp),
        )
        return OAuthToken(
            access_token=access_raw,
            token_type="Bearer",
            expires_in=self.access_token_ttl,
            scope=" ".join(scopes) if scopes else None,
            refresh_token=refresh_raw,
        )

    async def exchange_authorization_code(
        self,
        client: OAuthClientInformationFull,
        authorization_code: AuthorizationCode,
    ) -> OAuthToken:
        code_hash = _hash_token(authorization_code.code)
        with self._lock:
            conn = self._connect()
            try:
                cur = conn.execute(
                    "UPDATE auth_codes SET used = 1 WHERE code_hash = ? AND client_id = ? AND used = 0",
                    (code_hash, client.client_id),
                )
                if cur.rowcount == 0:
                    raise TokenError(error="invalid_grant", error_description="Authorization code already used.")
                token = self._mint_tokens(
                    conn,
                    client.client_id or authorization_code.client_id,
                    list(authorization_code.scopes),
                    authorization_code.resource,
                )
                conn.commit()
                return token
            finally:
                conn.close()

    async def load_refresh_token(
        self,
        client: OAuthClientInformationFull,
        refresh_token: str,
    ) -> RefreshToken | None:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    """
                    SELECT * FROM refresh_tokens
                    WHERE token_hash = ? AND client_id = ? AND revoked = 0
                    """,
                    (_hash_token(refresh_token), client.client_id),
                ).fetchone()
            finally:
                conn.close()
        if row is None or int(row["expires_at"]) < int(time.time()):
            return None
        return RefreshToken(
            token=refresh_token,
            client_id=str(row["client_id"]),
            scopes=json.loads(row["scopes_json"]),
            expires_at=int(row["expires_at"]),
            resource=row["resource"],
            subject="owner",
        )

    async def exchange_refresh_token(
        self,
        client: OAuthClientInformationFull,
        refresh_token: RefreshToken,
        scopes: list[str],
    ) -> OAuthToken:
        old_hash = _hash_token(refresh_token.token)
        target_scopes = list(scopes) if scopes else list(refresh_token.scopes)
        with self._lock:
            conn = self._connect()
            try:
                cur = conn.execute(
                    "UPDATE refresh_tokens SET revoked = 1 WHERE token_hash = ? AND client_id = ? AND revoked = 0",
                    (old_hash, client.client_id),
                )
                if cur.rowcount == 0:
                    raise TokenError(error="invalid_grant", error_description="Refresh token invalid or revoked.")
                token = self._mint_tokens(
                    conn,
                    client.client_id or refresh_token.client_id,
                    target_scopes,
                    refresh_token.resource,
                )
                conn.commit()
                return token
            finally:
                conn.close()

    async def load_access_token(self, token: str) -> AccessToken | None:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT * FROM access_tokens WHERE token_hash = ? AND revoked = 0",
                    (_hash_token(token),),
                ).fetchone()
            finally:
                conn.close()
        if row is None or int(row["expires_at"]) < int(time.time()):
            return None
        return AccessToken(
            token=token,
            client_id=str(row["client_id"]),
            scopes=json.loads(row["scopes_json"]),
            expires_at=int(row["expires_at"]),
            resource=row["resource"],
            subject="owner",
        )

    async def revoke_token(self, token: AccessToken | RefreshToken) -> None:
        tok_hash = _hash_token(token.token)
        with self._lock:
            conn = self._connect()
            try:
                conn.execute("UPDATE access_tokens SET revoked = 1 WHERE token_hash = ?", (tok_hash,))
                conn.execute("UPDATE refresh_tokens SET revoked = 1 WHERE token_hash = ?", (tok_hash,))
                conn.commit()
            finally:
                conn.close()

    def create_connection_token(
        self,
        label: str = "Connection token",
        ttl_hours: int = 24,
    ) -> dict[str, Any]:
        if isinstance(ttl_hours, bool) or not isinstance(ttl_hours, int):
            raise ValueError("ttl_hours must be an integer between 1 and 720.")
        if ttl_hours < 1 or ttl_hours > 720:
            raise ValueError("ttl_hours must be between 1 and 720.")
        clean_label = str(label or "").strip()[:60] or "Connection token"
        raw = f"hbr_mcp_{secrets.token_urlsafe(32)}"
        token_id = secrets.token_hex(6)
        tok_hash = _hash_token(raw)
        now = int(time.time())
        expires_at = now + ttl_hours * 3600
        with self._lock:
            conn = self._connect()
            try:
                conn.execute(
                    """
                    INSERT INTO access_tokens (token_hash, client_id, scopes_json, resource, expires_at, revoked)
                    VALUES (?, ?, ?, ?, ?, 0)
                    """,
                    (
                        tok_hash,
                        f"pat:{token_id}",
                        json.dumps(DEFAULT_SCOPES),
                        f"{self.public_url}/mcp",
                        expires_at,
                    ),
                )
                conn.execute(
                    """
                    INSERT INTO connection_tokens (id, token_hash, label, created_at, expires_at, revoked)
                    VALUES (?, ?, ?, ?, ?, 0)
                    """,
                    (token_id, tok_hash, clean_label, now, expires_at),
                )
                conn.commit()
            finally:
                conn.close()
        return {
            "id": token_id,
            "label": clean_label,
            "token": raw,
            "created_at": now,
            "expires_at": expires_at,
            "ttl_hours": ttl_hours,
        }

    def list_connection_tokens(self) -> list[dict[str, Any]]:
        now = int(time.time())
        with self._lock:
            conn = self._connect()
            try:
                rows = conn.execute(
                    """
                    SELECT id, label, created_at, expires_at, revoked
                    FROM connection_tokens
                    ORDER BY created_at DESC
                    LIMIT 50
                    """
                ).fetchall()
            finally:
                conn.close()
        result: list[dict[str, Any]] = []
        for row in rows:
            revoked = bool(row["revoked"])
            expires_at = int(row["expires_at"])
            result.append(
                {
                    "id": str(row["id"]),
                    "label": str(row["label"]),
                    "created_at": int(row["created_at"]),
                    "expires_at": expires_at,
                    "revoked": revoked,
                    "active": (not revoked) and expires_at >= now,
                }
            )
        return result

    def revoke_connection_token(self, token_id: str) -> bool:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT token_hash FROM connection_tokens WHERE id = ?",
                    (token_id,),
                ).fetchone()
                if row is None:
                    return False
                tok_hash = row["token_hash"]
                conn.execute("UPDATE connection_tokens SET revoked = 1 WHERE id = ?", (token_id,))
                conn.execute("UPDATE access_tokens SET revoked = 1 WHERE token_hash = ?", (tok_hash,))
                conn.commit()
                return True
            finally:
                conn.close()

    def revoke_all_tokens(self) -> dict[str, int]:
        with self._lock:
            conn = self._connect()
            try:
                c1 = conn.execute("UPDATE access_tokens SET revoked = 1 WHERE revoked = 0").rowcount
                c2 = conn.execute("UPDATE refresh_tokens SET revoked = 1 WHERE revoked = 0").rowcount
                c3 = conn.execute("UPDATE auth_codes SET used = 1 WHERE used = 0").rowcount
                c4 = conn.execute("DELETE FROM pending_auth").rowcount
                c5 = conn.execute("UPDATE transfer_tokens SET used = 1 WHERE used = 0").rowcount
                c6 = conn.execute("UPDATE connection_tokens SET revoked = 1 WHERE revoked = 0").rowcount
                conn.commit()
                return {
                    "access_tokens": c1,
                    "refresh_tokens": c2,
                    "auth_codes": c3,
                    "pending_auth": c4,
                    "transfer_tokens": c5,
                    "connection_tokens": c6,
                }
            finally:
                conn.close()

    def status_summary(self) -> dict[str, Any]:
        now = int(time.time())
        with self._lock:
            conn = self._connect()
            try:
                configured = conn.execute("SELECT COUNT(*) FROM auth_user").fetchone()[0] > 0
                clients = conn.execute("SELECT COUNT(*) FROM oauth_clients").fetchone()[0]
                active_at = conn.execute(
                    "SELECT COUNT(*) FROM access_tokens WHERE revoked = 0 AND expires_at >= ?",
                    (now,),
                ).fetchone()[0]
                active_rt = conn.execute(
                    "SELECT COUNT(*) FROM refresh_tokens WHERE revoked = 0 AND expires_at >= ?",
                    (now,),
                ).fetchone()[0]
                active_ct = conn.execute(
                    "SELECT COUNT(*) FROM connection_tokens WHERE revoked = 0 AND expires_at >= ?",
                    (now,),
                ).fetchone()[0]
                return {
                    "auth_configured": configured,
                    "registered_clients": clients,
                    "active_access_tokens": active_at,
                    "active_refresh_tokens": active_rt,
                    "active_connection_tokens": active_ct,
                }
            finally:
                conn.close()

    # --- Short-lived one-time file transfer URLs ---

    def create_transfer_token(self, action: str, file_path: str) -> tuple[str, float]:
        if action not in ("download", "upload"):
            raise ValueError("action must be 'download' or 'upload'")
        raw = f"hbr_tr_{secrets.token_urlsafe(32)}"
        expires_at = time.time() + self.transfer_token_ttl
        with self._lock:
            conn = self._connect()
            try:
                conn.execute("DELETE FROM transfer_tokens WHERE expires_at < ?", (time.time() - 3600,))
                conn.execute(
                    """
                    INSERT INTO transfer_tokens (token_hash, action, file_path, expires_at, used)
                    VALUES (?, ?, ?, ?, 0)
                    """,
                    (_hash_token(raw), action, str(Path(file_path).resolve()), expires_at),
                )
                conn.commit()
            finally:
                conn.close()
        return raw, expires_at

    def consume_transfer_token(self, raw_token: str, expected_action: str) -> str | None:
        tok_hash = _hash_token(raw_token)
        now = time.time()
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    """
                    SELECT action, file_path, expires_at, used FROM transfer_tokens
                    WHERE token_hash = ?
                    """,
                    (tok_hash,),
                ).fetchone()
                if (
                    row is None
                    or row["used"]
                    or row["action"] != expected_action
                    or float(row["expires_at"]) < now
                ):
                    return None
                cur = conn.execute(
                    "UPDATE transfer_tokens SET used = 1 WHERE token_hash = ? AND used = 0",
                    (tok_hash,),
                )
                conn.commit()
                if cur.rowcount == 0:
                    return None
                return str(row["file_path"])
            finally:
                conn.close()


def render_login_html(login_id: str, error: str = "") -> str:
    safe_id = html.escape(login_id, quote=True)
    error_block = (
        f'<div class="err">{html.escape(error)}</div>' if error else ""
    )
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>Harrbor MCP · Sign in</title>
<style>
  body {{
    margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
    background: radial-gradient(circle at 20% 20%, #102a30 0%, #07080c 55%);
    color: #fff; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Inter, sans-serif;
  }}
  .card {{
    width: min(380px, 92vw); padding: 28px; border-radius: 24px;
    background: rgba(16, 18, 24, 0.9); border: 1px solid rgba(255,255,255,0.12);
    box-shadow: 0 24px 64px rgba(0,0,0,0.6);
  }}
  h1 {{ margin: 0 0 6px; font-size: 22px; font-weight: 700; letter-spacing: -0.4px; }}
  p {{ margin: 0 0 20px; font-size: 13px; color: rgba(255,255,255,0.65); line-height: 1.4; }}
  label {{ display: block; font-size: 12px; color: rgba(255,255,255,0.75); margin: 12px 0 6px; }}
  input {{
    width: 100%; box-sizing: border-box; padding: 11px 14px; border-radius: 12px;
    border: 1px solid rgba(255,255,255,0.14); background: rgba(255,255,255,0.06);
    color: #fff; font-size: 14px; outline: none;
  }}
  input:focus {{ border-color: #14a2ad; }}
  button {{
    width: 100%; margin-top: 20px; padding: 12px; border: 0; border-radius: 999px;
    background: #0e7c86; color: #fff; font-size: 14px; font-weight: 600; cursor: pointer;
  }}
  button:hover {{ background: #1496a2; }}
  .err {{
    margin-bottom: 14px; padding: 10px 12px; border-radius: 12px;
    background: rgba(224,62,62,0.18); border: 1px solid rgba(224,62,62,0.45);
    color: #ffb3b3; font-size: 13px;
  }}
</style>
</head>
<body>
  <form class="card" method="post" action="/login">
    <h1>Harrbor MCP</h1>
    <p>Authorize Claude to access <strong>harrbor-oci</strong> with full control. Enter your password and 6-digit authenticator code.</p>
    {error_block}
    <input type="hidden" name="id" value="{safe_id}" />
    <label for="password">Password</label>
    <input id="password" name="password" type="password" autocomplete="current-password" required autofocus />
    <label for="totp">6-digit Authenticator Code</label>
    <input id="totp" name="totp" type="text" inputmode="numeric" pattern="[0-9]{{6}}" maxlength="6" placeholder="000000" required />
    <button type="submit">Authorize</button>
  </form>
</body>
</html>"""


def load_master_key() -> str:
    return os.environ.get("HARRBOR_MCP_MASTER_KEY", "").strip()
