"""Scoped local Unix-socket control daemon for Harrbor MCP (`harrbor-mcp-ctl`).

Runs independently on the host as user `ubuntu` so the Harrbor app (via `harrbor-api`)
can inspect status/audit logs, generate/revoke direct connection tokens, revoke all
tokens, and stop/start `harrbor-mcp` even while `harrbor-mcp` is stopped.

Only 6 allowlisted actions are accepted. No arbitrary shell execution is exposed.
"""

from __future__ import annotations

import json
import os
import re
import signal
import socketserver
import subprocess
import sys
from pathlib import Path
from typing import Any, Protocol

from auth import HarrborOAuthProvider, load_master_key
from tools import AuditLogger

MAX_REQUEST_BYTES = 64 * 1024
SERVICE_NAME = "harrbor-mcp"
TOKEN_ID_RE = re.compile(r"^[a-zA-Z0-9_-]{1,32}$")


class ServiceController(Protocol):
    def status(self) -> dict[str, Any]: ...
    def start(self) -> None: ...
    def stop(self) -> None: ...


class SystemdServiceController:
    """Controls only the hardcoded `harrbor-mcp` systemd unit."""

    def status(self) -> dict[str, Any]:
        try:
            active_proc = subprocess.run(
                ["systemctl", "is-active", SERVICE_NAME],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            state = (active_proc.stdout or active_proc.stderr or "unknown").strip() or "unknown"
        except Exception:
            state = "unknown"

        sub_state = "unknown"
        started_at = ""
        pid = 0
        try:
            show_proc = subprocess.run(
                [
                    "systemctl",
                    "show",
                    SERVICE_NAME,
                    "-p",
                    "SubState",
                    "-p",
                    "ActiveEnterTimestamp",
                    "-p",
                    "MainPID",
                    "--value",
                ],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            lines = (show_proc.stdout or "").splitlines()
            if len(lines) >= 1 and lines[0].strip():
                sub_state = lines[0].strip()
            if len(lines) >= 2:
                started_at = lines[1].strip()
            if len(lines) >= 3 and lines[2].strip().isdigit():
                pid = int(lines[2].strip())
        except Exception:
            pass

        return {
            "service_active": state == "active",
            "service_state": state,
            "sub_state": sub_state,
            "started_at": started_at,
            "pid": pid,
        }

    def start(self) -> None:
        proc = subprocess.run(
            ["sudo", "systemctl", "start", SERVICE_NAME],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        if proc.returncode != 0:
            detail = (proc.stderr or proc.stdout or f"exit {proc.returncode}").strip()
            raise RuntimeError(f"Failed to start {SERVICE_NAME}: {detail}")

    def stop(self) -> None:
        proc = subprocess.run(
            ["sudo", "systemctl", "stop", SERVICE_NAME],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        if proc.returncode != 0:
            detail = (proc.stderr or proc.stdout or f"exit {proc.returncode}").strip()
            raise RuntimeError(f"Failed to stop {SERVICE_NAME}: {detail}")


def _read_recent_audit(log_path: Path, limit: int = 25) -> list[dict[str, Any]]:
    if not log_path.exists() or not log_path.is_file():
        return []
    try:
        # Read tail bounded to last 128 KB to avoid scanning huge logs.
        with log_path.open("rb") as fh:
            fh.seek(0, os.SEEK_END)
            size = fh.tell()
            offset = max(0, size - 131072)
            fh.seek(offset)
            raw_lines = fh.read().decode("utf-8", errors="replace").splitlines()
    except OSError:
        return []

    entries: list[dict[str, Any]] = []
    for line in reversed(raw_lines):
        line = line.strip()
        if not line:
            continue
        try:
            parsed = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(parsed, dict):
            entries.append(
                {
                    "ts": str(parsed.get("ts", "")),
                    "tool": str(parsed.get("tool", "")),
                    "args": str(parsed.get("args", "")),
                    "ok": bool(parsed.get("ok", False)),
                    "exit_code": parsed.get("exit_code"),
                    "duration_ms": int(parsed.get("duration_ms", 0) or 0),
                }
            )
        if len(entries) >= limit:
            break
    return entries


def _build_status_payload(
    provider: HarrborOAuthProvider,
    audit_logger: AuditLogger,
    svc: ServiceController,
) -> dict[str, Any]:
    svc_info = svc.status()
    summary = provider.status_summary()
    return {
        "ok": True,
        "available": True,
        "connector_url": f"{provider.public_url}/mcp",
        **svc_info,
        **summary,
        "connection_tokens": provider.list_connection_tokens(),
        "recent_audit": _read_recent_audit(audit_logger.log_path, limit=25),
    }


def _handle_request(
    req: dict[str, Any],
    provider: HarrborOAuthProvider,
    audit_logger: AuditLogger,
    svc: ServiceController,
) -> dict[str, Any]:
    action = str(req.get("action", "")).strip()

    if action == "status":
        return _build_status_payload(provider, audit_logger, svc)

    if action == "start":
        svc.start()
        audit_logger.log(tool="mcp_ctl", args_summary="action=start", ok=True, exit_code=0)
        return _build_status_payload(provider, audit_logger, svc)

    if action == "stop":
        svc.stop()
        audit_logger.log(tool="mcp_ctl", args_summary="action=stop", ok=True, exit_code=0)
        return _build_status_payload(provider, audit_logger, svc)

    if action == "revoke_all":
        counts = provider.revoke_all_tokens()
        audit_logger.log(
            tool="mcp_ctl",
            args_summary=f"action=revoke_all access={counts.get('access_tokens', 0)} conn={counts.get('connection_tokens', 0)}",
            ok=True,
            exit_code=0,
        )
        payload = _build_status_payload(provider, audit_logger, svc)
        payload["revoked"] = counts
        return payload

    if action == "create_token":
        label = str(req.get("label", "Connection token")).strip()[:60] or "Connection token"
        raw_ttl = req.get("ttl_hours", 24)
        if isinstance(raw_ttl, bool):
            raise ValueError("ttl_hours must be an integer between 1 and 720.")
        try:
            ttl_hours = int(raw_ttl)
        except (TypeError, ValueError) as exc:
            raise ValueError("ttl_hours must be an integer between 1 and 720.") from exc
        res = provider.create_connection_token(label=label, ttl_hours=ttl_hours)
        # Never log the raw token value.
        audit_logger.log(
            tool="mcp_ctl",
            args_summary=f"action=create_token id={res['id']} label={res['label']} ttl_hours={res['ttl_hours']}",
            ok=True,
            exit_code=0,
        )
        return {
            "ok": True,
            "connector_url": f"{provider.public_url}/mcp",
            **res,
        }

    if action == "revoke_token":
        token_id = str(req.get("token_id", "")).strip()
        if not TOKEN_ID_RE.match(token_id):
            raise ValueError("Invalid token_id.")
        revoked = provider.revoke_connection_token(token_id)
        audit_logger.log(
            tool="mcp_ctl",
            args_summary=f"action=revoke_token id={token_id} found={revoked}",
            ok=True,
            exit_code=0,
        )
        return {"ok": True, "revoked": revoked, "token_id": token_id}

    return {"ok": False, "error": f"Unknown action: {action or '(empty)'}"}


class _CtlUnixServer(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(
        self,
        socket_path: str,
        provider: HarrborOAuthProvider,
        audit_logger: AuditLogger,
        service_controller: ServiceController,
    ) -> None:
        self.provider = provider
        self.audit_logger = audit_logger
        self.service_controller = service_controller
        super().__init__(socket_path, _CtlRequestHandler)


class _CtlRequestHandler(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        server: _CtlUnixServer = self.server  # type: ignore[assignment]
        try:
            raw = self.rfile.readline(MAX_REQUEST_BYTES + 1)
            if not raw:
                return
            if len(raw) > MAX_REQUEST_BYTES:
                resp: dict[str, Any] = {"ok": False, "error": "Request too large."}
            else:
                req = json.loads(raw.decode("utf-8"))
                if not isinstance(req, dict):
                    resp = {"ok": False, "error": "Request must be a JSON object."}
                else:
                    resp = _handle_request(
                        req,
                        server.provider,
                        server.audit_logger,
                        server.service_controller,
                    )
        except ValueError as exc:
            resp = {"ok": False, "error": str(exc)}
        except Exception as exc:
            resp = {"ok": False, "error": str(exc)}
        try:
            self.wfile.write((json.dumps(resp, ensure_ascii=False) + "\n").encode("utf-8"))
            self.wfile.flush()
        except OSError:
            pass


def start_ctl_server(
    socket_path: Path | str,
    provider: HarrborOAuthProvider,
    audit_logger: AuditLogger,
    service_controller: ServiceController | None = None,
) -> _CtlUnixServer:
    sock = Path(socket_path)
    sock.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(sock.parent, 0o755)
    except OSError:
        pass
    if sock.exists():
        sock.unlink()
    svc = service_controller or SystemdServiceController()
    srv = _CtlUnixServer(str(sock), provider, audit_logger, svc)
    try:
        os.chmod(sock, 0o660)
    except OSError:
        pass
    return srv


def _load_env_file(env_path: Path) -> None:
    if not env_path.exists():
        return
    for raw in env_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def main() -> int:
    _load_env_file(Path("/opt/harrbor/harrbor-mcp/.env"))
    db_path = Path(os.environ.get("HARRBOR_MCP_DB_FILE", "/opt/harrbor/harrbor-mcp/data/mcp.db"))
    public_url = os.environ.get("HARRBOR_MCP_PUBLIC_URL", "https://mcp.harrbor.com")
    audit_log = Path(os.environ.get("HARRBOR_MCP_AUDIT_LOG", "/var/log/harrbor-mcp/audit.log"))
    socket_path = Path(
        os.environ.get("HARRBOR_MCP_CTL_SOCKET", "/opt/harrbor/harrbor-mcp/ctl/mcp-ctl.sock")
    )
    master_key = load_master_key()
    if not master_key:
        print("ERROR: HARRBOR_MCP_MASTER_KEY is not set.", file=sys.stderr)
        return 1

    provider = HarrborOAuthProvider(db_path=db_path, public_url=public_url, master_key=master_key)
    audit_logger = AuditLogger(audit_log)
    srv = start_ctl_server(socket_path, provider, audit_logger)

    def _stop_handler(_signum: int, _frame: Any) -> None:
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, _stop_handler)
    signal.signal(signal.SIGINT, _stop_handler)
    print(f"harrbor-mcp-ctl listening on {socket_path}", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()
        try:
            socket_path.unlink(missing_ok=True)
        except OSError:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
