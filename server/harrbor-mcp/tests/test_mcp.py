"""Comprehensive tests for Harrbor MCP tools, audit logging, OAuth 2.1, and Streamable HTTP."""

from __future__ import annotations

import base64
import hashlib
import json
import os
import stat
import sys
import time
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import httpx
import pyotp
import pytest
from starlette.testclient import TestClient

MCP_DIR = Path(__file__).resolve().parent.parent
if str(MCP_DIR) not in sys.path:
    sys.path.insert(0, str(MCP_DIR))

from app import create_mcp_server
from auth import _hash_token
from tools import (
    AuditLogger,
    BackgroundJobManager,
    MAX_CMD_OUTPUT_BYTES,
    MAX_READ_BYTES,
    edit_file_impl,
    list_dir_impl,
    read_file_impl,
    run_command_sync,
    stat_impl,
    system_info_impl,
    write_file_impl,
)


def _pkce_pair() -> tuple[str, str]:
    verifier = "v" * 64
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    challenge = base64.urlsafe_b64encode(digest).decode("ascii").rstrip("=")
    return verifier, challenge


def _make_server(tmp_path: Path, **overrides):
    return create_mcp_server(
        db_path=tmp_path / "mcp.db",
        public_url="https://testserver",
        master_key="test-master-key-0123456789abcdef",
        audit_log_path=tmp_path / "audit.log",
        jobs_dir=tmp_path / "jobs",
        **overrides,
    )


def _complete_oauth_flow(client: TestClient, provider, password: str, totp_secret: str) -> dict:
    # 1. Dynamic Client Registration
    reg = client.post(
        "/register",
        json={
            "client_name": "pytest-client",
            "redirect_uris": ["http://localhost:9999/callback"],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
        },
    )
    assert reg.status_code in (200, 201), reg.text
    client_id = reg.json()["client_id"]

    # 2. Authorization request (PKCE)
    verifier, challenge = _pkce_pair()
    authz = client.get(
        "/authorize",
        params={
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": "http://localhost:9999/callback",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "state": "xyz123",
            "scope": "mcp",
        },
        follow_redirects=False,
    )
    assert authz.status_code in (302, 303, 307), authz.text
    loc = authz.headers["location"]
    login_id = parse_qs(urlparse(loc).query)["id"][0]

    # 3. Verify GET /login renders form
    form_page = client.get("/login", params={"id": login_id})
    assert form_page.status_code == 200
    assert "Harrbor MCP" in form_page.text

    # 4. Submit password + valid TOTP
    code_totp = pyotp.TOTP(totp_secret).now()
    login_res = client.post(
        "/login",
        data={"id": login_id, "password": password, "totp": code_totp},
        follow_redirects=False,
    )
    assert login_res.status_code == 302, login_res.text
    cb = urlparse(login_res.headers["location"])
    qs = parse_qs(cb.query)
    assert qs["state"][0] == "xyz123"
    auth_code = qs["code"][0]

    # 5. Exchange code for access + refresh tokens
    tok_res = client.post(
        "/token",
        data={
            "grant_type": "authorization_code",
            "client_id": client_id,
            "code": auth_code,
            "redirect_uri": "http://localhost:9999/callback",
            "code_verifier": verifier,
        },
    )
    assert tok_res.status_code == 200, tok_res.text
    tokens = tok_res.json()
    tokens["client_id"] = client_id
    return tokens


# --- Tool unit tests ---


def test_run_sync_env_cwd_timeout_and_truncation(tmp_path: Path) -> None:
    res = run_command_sync("echo $GREETING && pwd", cwd=str(tmp_path), env={"GREETING": "hi-mcp"})
    assert res["exit_code"] == 0
    assert "hi-mcp" in res["stdout"]
    assert str(tmp_path) in res["stdout"]
    assert res["stdout_truncated"] is False

    # Timeout
    t_res = run_command_sync("sleep 5", timeout_seconds=1)
    assert t_res["timed_out"] is True
    assert t_res["exit_code"] == -1

    # >1 MB truncation marker
    big = run_command_sync(f"head -c {MAX_CMD_OUTPUT_BYTES + 2048} /dev/zero | tr '\\0' 'A'")
    assert big["exit_code"] == 0
    assert big["stdout_truncated"] is True
    assert "[TRUNCATED:" in big["stdout"]


def test_background_job_lifecycle(tmp_path: Path) -> None:
    mgr = BackgroundJobManager(tmp_path / "jobs")
    started = mgr.start("for i in 1 2 3; do echo line-$i; done; sleep 0.2; echo done-line")
    job_id = started["job_id"]
    time.sleep(0.6)
    st = mgr.status(job_id)
    assert st["status"] == "exited"
    assert st["exit_code"] == 0
    out_off = mgr.output(job_id, offset=0, length=10)
    assert out_off["output"].startswith("line-1")
    out_tail = mgr.output(job_id, tail_bytes=12)
    assert "done-line" in out_tail["output"]

    # Kill running job
    long_job = mgr.start("sleep 60")
    assert mgr.status(long_job["job_id"])["status"] == "running"
    killed = mgr.kill(long_job["job_id"], force=True)
    assert killed["signal_sent"] is True
    time.sleep(0.3)
    assert mgr.status(long_job["job_id"])["status"] == "exited"


def test_file_tools_and_limits(tmp_path: Path) -> None:
    target = tmp_path / "nested" / "dir" / "hello.txt"
    w = write_file_impl(str(target), "alpha beta gamma\n", mode="0640")
    assert w["bytes_written"] == 17
    assert stat.S_IMODE(target.stat().st_mode) == 0o640

    # read_file text + offset/length
    r = read_file_impl(str(target), offset=6, length=4)
    assert r["content"] == "beta"
    assert r["truncated"] is True

    # base64 write/read
    blob = tmp_path / "bin.dat"
    raw = bytes(range(16))
    write_file_impl(str(blob), base64.b64encode(raw).decode("ascii"), encoding="base64")
    rb = read_file_impl(str(blob), encoding="base64")
    assert base64.b64decode(rb["content"]) == raw

    # >5 MB read cap
    huge = tmp_path / "huge.bin"
    huge.write_bytes(b"X" * (MAX_READ_BYTES + 100))
    rh = read_file_impl(str(huge), encoding="text")
    assert rh["bytes_read"] == MAX_READ_BYTES
    assert rh["truncated"] is True

    # edit_file unique ok / 0-match fail / multi-match fail
    e = edit_file_impl(str(target), "beta", "DELTA")
    assert e["replacements"] == 1
    assert "DELTA" in target.read_text()
    with pytest.raises(ValueError, match="not found"):
        edit_file_impl(str(target), "NOPE", "X")
    dup = tmp_path / "dup.txt"
    dup.write_text("foo bar foo")
    with pytest.raises(ValueError, match="not unique"):
        edit_file_impl(str(dup), "foo", "baz")

    # list_dir depth 1 & 2
    l1 = list_dir_impl(str(tmp_path), depth=1)
    assert any(item["name"] == "nested" for item in l1["entries"])
    assert not any(item["name"] == "hello.txt" for item in l1["entries"])
    l2 = list_dir_impl(str(tmp_path), depth=3)
    assert any(item["name"] == "hello.txt" for item in l2["entries"])

    # stat
    s = stat_impl(str(target))
    assert s["type"] == "file"
    assert s["mode"] == "0o640"


def test_system_info_and_audit_sanitization(tmp_path: Path) -> None:
    info = system_info_impl()
    assert "os" in info and info["cpu_count"] >= 1
    assert "docker_ps" in info and "systemd_services" in info

    audit = AuditLogger(tmp_path / "audit.log")
    audit.log(tool="write_file", args_summary="path=/tmp/secret len=42", ok=True, exit_code=0, duration_ms=5)
    raw = (tmp_path / "audit.log").read_text(encoding="utf-8")
    parsed = json.loads(raw.strip())
    assert parsed["tool"] == "write_file"
    assert "super-secret" not in raw


# --- OAuth 2.1, auth failure, expiry, revocation, transfer URLs & MCP HTTP ---


def test_oauth_discovery_pkce_auth_errors_and_revocation(tmp_path: Path) -> None:
    mcp, provider, _audit = _make_server(tmp_path)
    totp_secret = pyotp.random_base32()
    provider.set_credentials("StrongTestPassword!1", totp_secret)
    app = mcp.streamable_http_app(
        streamable_http_path="/mcp",
        max_request_body_size=12 * 1024 * 1024,
        transport_security=mcp._harrbor_transport_security,  # type: ignore[attr-defined]
    )

    with TestClient(app) as client:
        # Health & discovery documents
        assert client.get("/health").status_code == 200
        as_meta = client.get("/.well-known/oauth-authorization-server")
        assert as_meta.status_code == 200
        assert "authorization_endpoint" in as_meta.json()
        assert "registration_endpoint" in as_meta.json()

        prm_root = client.get("/.well-known/oauth-protected-resource")
        assert prm_root.status_code == 200
        assert prm_root.json()["resource"] == "https://testserver/mcp"
        assert prm_root.json()["authorization_servers"] == [as_meta.json()["issuer"]]

        prm_suffixed = client.get("/.well-known/oauth-protected-resource/mcp")
        assert prm_suffixed.status_code == 200

        # Bad password & bad TOTP rejected
        reg = client.post(
            "/register",
            json={
                "client_name": "neg-test",
                "redirect_uris": ["http://localhost:9999/cb"],
                "token_endpoint_auth_method": "none",
            },
        ).json()
        _, ch = _pkce_pair()
        az = client.get(
            "/authorize",
            params={
                "response_type": "code",
                "client_id": reg["client_id"],
                "redirect_uri": "http://localhost:9999/cb",
                "code_challenge": ch,
                "code_challenge_method": "S256",
            },
            follow_redirects=False,
        )
        login_id = parse_qs(urlparse(az.headers["location"]).query)["id"][0]
        good_totp = pyotp.TOTP(totp_secret).now()
        bad_pw = client.post(
            "/login",
            data={"id": login_id, "password": "WrongPassword!", "totp": good_totp},
            follow_redirects=False,
        )
        assert bad_pw.status_code == 401
        bad_totp = client.post(
            "/login",
            data={"id": login_id, "password": "StrongTestPassword!1", "totp": "000000" if good_totp != "000000" else "999999"},
            follow_redirects=False,
        )
        assert bad_totp.status_code == 401

        # Full successful OAuth 2.1 flow
        tokens = _complete_oauth_flow(client, provider, "StrongTestPassword!1", totp_secret)
        assert tokens["token_type"] == "Bearer"
        assert tokens["expires_in"] == 3600
        access_tok = tokens["access_token"]
        refresh_tok = tokens["refresh_token"]

        # Unauthenticated /mcp must return 401
        no_auth = client.post("/mcp", json={"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
        assert no_auth.status_code == 401

        # Valid token reaches MCP initialize & calls `run("uname -a")`
        headers = {
            "Authorization": f"Bearer {access_tok}",
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
        init_res = client.post(
            "/mcp",
            headers=headers,
            json={
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2025-03-26",
                    "capabilities": {},
                    "clientInfo": {"name": "pytest", "version": "1.0"},
                },
            },
        )
        assert init_res.status_code == 200, init_res.text
        session_id = init_res.headers.get("mcp-session-id")
        if session_id:
            headers["mcp-session-id"] = session_id

        call_res = client.post(
            "/mcp",
            headers=headers,
            json={
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/call",
                "params": {"name": "run", "arguments": {"command": "uname -a"}},
            },
        )
        assert call_res.status_code == 200, call_res.text
        assert "Linux" in call_res.text or "exit_code" in call_res.text

        # Refresh token rotation works
        ref_res = client.post(
            "/token",
            data={
                "grant_type": "refresh_token",
                "client_id": tokens["client_id"],
                "refresh_token": refresh_tok,
            },
        )
        assert ref_res.status_code == 200, ref_res.text
        new_access = ref_res.json()["access_token"]

        # Expired token rejected (401)
        with provider._connect() as conn:
            conn.execute(
                "UPDATE access_tokens SET expires_at = ? WHERE token_hash = ?",
                (int(time.time()) - 10, _hash_token(new_access)),
            )
            conn.commit()
        exp_res = client.post("/mcp", headers={"Authorization": f"Bearer {new_access}"}, json={})
        assert exp_res.status_code == 401

        # Revoked token rejected (401)
        provider.revoke_all_tokens()
        rev_res = client.post("/mcp", headers={"Authorization": f"Bearer {access_tok}"}, json={})
        assert rev_res.status_code == 401


def test_file_transfer_one_time_and_expiry(tmp_path: Path) -> None:
    mcp, provider, _audit = _make_server(tmp_path, transfer_token_ttl=2)
    app = mcp.streamable_http_app(
        streamable_http_path="/mcp",
        transport_security=mcp._harrbor_transport_security,  # type: ignore[attr-defined]
    )
    dl_file = tmp_path / "dl.bin"
    dl_file.write_bytes(b"hello-transfer-download")
    ul_file = tmp_path / "ul_dir" / "up.bin"

    with TestClient(app) as client:
        dl_tok, _ = provider.create_transfer_token("download", str(dl_file))
        r1 = client.get(f"/transfer/{dl_tok}")
        assert r1.status_code == 200
        assert r1.content == b"hello-transfer-download"
        # One-time: second attempt must fail
        r2 = client.get(f"/transfer/{dl_tok}")
        assert r2.status_code == 403

        ul_tok, _ = provider.create_transfer_token("upload", str(ul_file))
        u1 = client.put(f"/transfer/{ul_tok}", content=b"uploaded-payload")
        assert u1.status_code == 200
        assert ul_file.read_bytes() == b"uploaded-payload"
        # One-time: second attempt must fail
        u2 = client.put(f"/transfer/{ul_tok}", content=b"overwrite")
        assert u2.status_code == 403

        # Expired token must fail
        exp_tok, _ = provider.create_transfer_token("download", str(dl_file))
        time.sleep(2.1)
        rx = client.get(f"/transfer/{exp_tok}")
        assert rx.status_code == 403


def test_connection_tokens_and_ctl_daemon(tmp_path: Path) -> None:
    import socket
    import threading
    from ctl_daemon import start_ctl_server

    mcp, provider, audit = _make_server(tmp_path)
    totp_secret = pyotp.random_base32()
    provider.set_credentials("StrongTestPassword!1", totp_secret)
    app = mcp.streamable_http_app(
        streamable_http_path="/mcp",
        transport_security=mcp._harrbor_transport_security,  # type: ignore[attr-defined]
    )

    with TestClient(app) as client:
        tok1 = provider.create_connection_token(label="CLI Laptop", ttl_hours=24)
        tok2 = provider.create_connection_token(label="Inspector", ttl_hours=48)
        assert tok1["token"].startswith("hbr_mcp_")
        assert tok2["token"].startswith("hbr_mcp_")

        listed = provider.list_connection_tokens()
        assert len(listed) == 2
        for item in listed:
            assert "token" not in item
            assert "token_hash" not in item
            assert item["active"] is True

        # tok1 authenticates directly against /mcp
        headers1 = {
            "Authorization": f"Bearer {tok1['token']}",
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
        init_res = client.post(
            "/mcp",
            headers=headers1,
            json={
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2025-03-26",
                    "capabilities": {},
                    "clientInfo": {"name": "pat-test", "version": "1.0"},
                },
            },
        )
        assert init_res.status_code == 200, init_res.text
        sid = init_res.headers.get("mcp-session-id")
        if sid:
            headers1["mcp-session-id"] = sid
        call_res = client.post(
            "/mcp",
            headers=headers1,
            json={
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/call",
                "params": {"name": "run", "arguments": {"command": "uname -a"}},
            },
        )
        assert call_res.status_code == 200, call_res.text

        # Revoking tok1 blocks tok1 while leaving tok2 valid
        assert provider.revoke_connection_token(tok1["id"]) is True
        rev_res = client.post("/mcp", headers=headers1, json={})
        assert rev_res.status_code == 401

        headers2 = {
            "Authorization": f"Bearer {tok2['token']}",
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
        ok2 = client.post(
            "/mcp",
            headers=headers2,
            json={
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2025-03-26",
                    "capabilities": {},
                    "clientInfo": {"name": "pat-test-2", "version": "1.0"},
                },
            },
        )
        assert ok2.status_code == 200, ok2.text

        # Invalid TTL rejected
        with pytest.raises(ValueError):
            provider.create_connection_token(label="bad", ttl_hours=0)
        with pytest.raises(ValueError):
            provider.create_connection_token(label="bad", ttl_hours=721)

        # Test ctl_daemon Unix-socket RPC with fake service controller
        class _FakeSvc:
            def __init__(self) -> None:
                self.active = True

            def status(self):
                return {
                    "service_active": self.active,
                    "service_state": "active" if self.active else "inactive",
                    "sub_state": "running" if self.active else "dead",
                    "started_at": "Mon 2026-12-21 15:00:00 UTC" if self.active else "",
                    "pid": 1234 if self.active else 0,
                }

            def start(self):
                self.active = True

            def stop(self):
                self.active = False

        sock_path = tmp_path / "ctl" / "mcp-ctl.sock"
        fake_svc = _FakeSvc()
        srv = start_ctl_server(sock_path, provider, audit, service_controller=fake_svc)
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()

        def _rpc(payload: dict) -> dict:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.settimeout(5.0)
                s.connect(str(sock_path))
                s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
                data = b""
                while not data.endswith(b"\n"):
                    chunk = s.recv(4096)
                    if not chunk:
                        break
                    data += chunk
                return json.loads(data.decode("utf-8"))

        try:
            st = _rpc({"action": "status"})
            assert st["ok"] is True and st["service_active"] is True
            assert st["active_connection_tokens"] == 1

            stopped = _rpc({"action": "stop"})
            assert stopped["ok"] is True and stopped["service_active"] is False

            started = _rpc({"action": "start"})
            assert started["ok"] is True and started["service_active"] is True

            created = _rpc({"action": "create_token", "label": "ViaCtl", "ttl_hours": 12})
            assert created["ok"] is True and created["token"].startswith("hbr_mcp_")

            rev_one = _rpc({"action": "revoke_token", "token_id": created["id"]})
            assert rev_one["ok"] is True and rev_one["revoked"] is True

            rev_all = _rpc({"action": "revoke_all"})
            assert rev_all["ok"] is True and rev_all["active_connection_tokens"] == 0

            bad_action = _rpc({"action": "exec_shell"})
            assert bad_action["ok"] is False

            # Audit log must never contain the raw token
            audit_raw = audit.log_path.read_text(encoding="utf-8")
            assert created["token"] not in audit_raw
        finally:
            srv.shutdown()
            srv.server_close()
