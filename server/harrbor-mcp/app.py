"""Harrbor remote MCP server (official MCP Python SDK v2, Streamable HTTP + OAuth 2.1)."""

from __future__ import annotations

import os
import secrets
import time
import uuid
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

from mcp.server.auth.settings import AuthSettings, ClientRegistrationOptions, RevocationOptions
from mcp.server.mcpserver import MCPServer
from mcp.server.transport_security import TransportSecuritySettings
from pydantic import AnyHttpUrl
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import FileResponse, HTMLResponse, JSONResponse, RedirectResponse, Response

from auth import (
    DEFAULT_SCOPES,
    HarrborOAuthProvider,
    load_master_key,
    render_login_html,
)
from tools import (
    AuditLogger,
    BackgroundJobManager,
    edit_file_impl,
    list_dir_impl,
    read_file_impl,
    run_command_sync,
    stat_impl,
    system_info_impl,
    write_file_impl,
)


def _client_ip(request: Request) -> str:
    cf = (request.headers.get("cf-connecting-ip") or "").strip()
    if cf:
        return cf[:64]
    xff = (request.headers.get("x-forwarded-for") or "").strip()
    if xff:
        return xff.split(",", 1)[0].strip()[:64]
    if request.client and request.client.host:
        return str(request.client.host)[:64]
    return "unknown"


def create_mcp_server(
    *,
    db_path: Path | None = None,
    public_url: str | None = None,
    master_key: str | None = None,
    audit_log_path: Path | None = None,
    jobs_dir: Path | None = None,
    access_token_ttl: int = 3600,
    refresh_token_ttl: int = 30 * 24 * 3600,
    transfer_token_ttl: int = 900,
) -> tuple[MCPServer, HarrborOAuthProvider, AuditLogger]:
    resolved_public = (public_url or os.environ.get("HARRBOR_MCP_PUBLIC_URL", "https://mcp.harrbor.com")).rstrip("/")
    resolved_db = Path(db_path or os.environ.get("HARRBOR_MCP_DB_FILE", "/opt/harrbor/harrbor-mcp/data/mcp.db"))
    resolved_audit = Path(audit_log_path or os.environ.get("HARRBOR_MCP_AUDIT_LOG", "/var/log/harrbor-mcp/audit.log"))
    resolved_jobs = Path(jobs_dir or os.environ.get("HARRBOR_MCP_JOBS_DIR", "/tmp/harrbor-mcp-jobs"))
    resolved_key = master_key or load_master_key()
    if not resolved_key:
        resolved_key = secrets.token_hex(32)

    provider = HarrborOAuthProvider(
        db_path=resolved_db,
        public_url=resolved_public,
        master_key=resolved_key,
        access_token_ttl=access_token_ttl,
        refresh_token_ttl=refresh_token_ttl,
        transfer_token_ttl=transfer_token_ttl,
    )
    audit = AuditLogger(resolved_audit)
    jobs = BackgroundJobManager(resolved_jobs)

    parsed_pub = urlparse(resolved_public)
    public_host = parsed_pub.netloc or "mcp.harrbor.com"
    allowed_hosts = list(
        dict.fromkeys([public_host, "127.0.0.1:8090", "localhost:8090", "127.0.0.1", "localhost", "testserver"])
    )
    allowed_origins = list(
        dict.fromkeys([resolved_public, "https://claude.ai", "http://127.0.0.1:8090", "http://localhost:8090"])
    )

    auth_settings = AuthSettings(
        issuer_url=AnyHttpUrl(resolved_public),
        resource_server_url=AnyHttpUrl(f"{resolved_public}/mcp"),
        client_registration_options=ClientRegistrationOptions(
            enabled=True,
            valid_scopes=DEFAULT_SCOPES,
            default_scopes=DEFAULT_SCOPES,
        ),
        revocation_options=RevocationOptions(enabled=True),
        scopes_supported=DEFAULT_SCOPES,
    )

    mcp = MCPServer(
        name="harrbor-mcp",
        title="Harrbor Server Control",
        instructions="Full-control remote server MCP for harrbor-oci.",
        version="1.0.0",
        auth_server_provider=provider,
        auth=auth_settings,
    )

    def _audit_wrap(tool_name: str, summary: str, fn: Any) -> Any:
        t0 = time.monotonic()
        try:
            res = fn()
            rc = res.get("exit_code") if isinstance(res, dict) else None
            audit.log(
                tool=tool_name,
                args_summary=summary,
                ok=True,
                exit_code=rc,
                duration_ms=int((time.monotonic() - t0) * 1000),
            )
            return res
        except Exception as exc:
            audit.log(
                tool=tool_name,
                args_summary=f"{summary} ERR={type(exc).__name__}",
                ok=False,
                exit_code=-1,
                duration_ms=int((time.monotonic() - t0) * 1000),
            )
            raise

    # --- Full-control MCP tools ---

    @mcp.tool()
    def run(
        command: str,
        cwd: str | None = None,
        env: dict[str, str] | None = None,
        timeout_seconds: int = 300,
    ) -> dict[str, Any]:
        """Run a shell command on harrbor-oci (timeout up to 1800s, output capped at 1 MB per stream)."""
        env_keys = ",".join(sorted(env.keys())) if env else ""
        summary = f"cwd={cwd or '.'} timeout={timeout_seconds}s env=[{env_keys}] cmd={command[:120]}"
        return _audit_wrap(
            "run",
            summary,
            lambda: run_command_sync(command, cwd=cwd, env=env, timeout_seconds=timeout_seconds),
        )

    @mcp.tool()
    def run_background(
        command: str,
        cwd: str | None = None,
        env: dict[str, str] | None = None,
    ) -> dict[str, Any]:
        """Start a detached background shell job and return its job_id and PID."""
        env_keys = ",".join(sorted(env.keys())) if env else ""
        summary = f"cwd={cwd or '.'} env=[{env_keys}] cmd={command[:120]}"
        return _audit_wrap("run_background", summary, lambda: jobs.start(command, cwd=cwd, env=env))

    @mcp.tool()
    def job_status(job_id: str) -> dict[str, Any]:
        """Check status, exit code, and output size of a background job."""
        return _audit_wrap("job_status", f"job_id={job_id}", lambda: jobs.status(job_id))

    @mcp.tool()
    def job_output(
        job_id: str,
        offset: int | None = None,
        length: int = 65536,
        tail_bytes: int | None = None,
    ) -> dict[str, Any]:
        """Read output of a background job by byte offset or tail_bytes (up to 1 MB)."""
        summary = f"job_id={job_id} offset={offset} length={length} tail={tail_bytes}"
        return _audit_wrap(
            "job_output",
            summary,
            lambda: jobs.output(job_id, offset=offset, length=length, tail_bytes=tail_bytes),
        )

    @mcp.tool()
    def job_kill(job_id: str, force: bool = False) -> dict[str, Any]:
        """Terminate (SIGTERM) or force-kill (SIGKILL) a background job process group."""
        return _audit_wrap(
            "job_kill",
            f"job_id={job_id} force={force}",
            lambda: jobs.kill(job_id, force=force),
        )

    @mcp.tool()
    def read_file(
        path: str,
        offset: int = 0,
        length: int | None = None,
        encoding: str = "text",
    ) -> dict[str, Any]:
        """Read up to 5 MB from a file as UTF-8 text or base64."""
        return _audit_wrap(
            "read_file",
            f"path={path} offset={offset} len={length} enc={encoding}",
            lambda: read_file_impl(path, offset=offset, length=length, encoding=encoding),
        )

    @mcp.tool()
    def write_file(
        path: str,
        content: str,
        encoding: str = "text",
        mode: str | None = None,
    ) -> dict[str, Any]:
        """Atomically write text or base64 content to a file, creating parent directories."""
        return _audit_wrap(
            "write_file",
            f"path={path} enc={encoding} len={len(content)} mode={mode}",
            lambda: write_file_impl(path, content, encoding=encoding, mode=mode),
        )

    @mcp.tool()
    def edit_file(path: str, target: str, replacement: str) -> dict[str, Any]:
        """Replace an exact unique string in a file; fails if 0 or >1 matches exist."""
        return _audit_wrap(
            "edit_file",
            f"path={path} target_len={len(target)} repl_len={len(replacement)}",
            lambda: edit_file_impl(path, target, replacement),
        )

    @mcp.tool()
    def list_dir(path: str, depth: int = 1) -> dict[str, Any]:
        """List directory contents with optional recursion depth (1..5)."""
        return _audit_wrap(
            "list_dir",
            f"path={path} depth={depth}",
            lambda: list_dir_impl(path, depth=depth),
        )

    @mcp.tool()
    def stat(path: str) -> dict[str, Any]:
        """Return file or directory metadata (type, size, mode, uid/gid, mtime)."""
        return _audit_wrap("stat", f"path={path}", lambda: stat_impl(path))

    @mcp.tool()
    def file_transfer(action: str, path: str) -> dict[str, Any]:
        """Create a short-lived (15 min) one-time HTTPS URL to upload or download a large file."""
        def _create() -> dict[str, Any]:
            raw_tok, exp = provider.create_transfer_token(action, path)
            return {
                "action": action,
                "path": str(Path(path).resolve()),
                "url": f"{resolved_public}/transfer/{raw_tok}",
                "method": "GET" if action == "download" else "PUT",
                "expires_at": exp,
                "one_time": True,
            }

        return _audit_wrap("file_transfer", f"action={action} path={path}", _create)

    @mcp.tool()
    def system_info() -> dict[str, Any]:
        """Return OS, CPU, RAM, disk, docker ps, and systemd status of Harrbor services."""
        return _audit_wrap("system_info", "", system_info_impl)

    # --- Custom HTTP routes (health, PRM root alias, OAuth login, one-time transfers) ---

    @mcp.custom_route("/health", methods=["GET"])
    async def health_route(request: Request) -> Response:
        return JSONResponse({"ok": True, "service": "harrbor-mcp"})

    @mcp.custom_route("/.well-known/oauth-protected-resource", methods=["GET"])
    async def prm_root_route(request: Request) -> Response:
        return JSONResponse(
            {
                "resource": f"{resolved_public}/mcp",
                "authorization_servers": [f"{resolved_public}/"],
                "scopes_supported": DEFAULT_SCOPES,
                "bearer_methods_supported": ["header"],
            }
        )

    @mcp.custom_route("/login", methods=["GET"])
    async def login_get(request: Request) -> Response:
        login_id = (request.query_params.get("id") or "").strip()
        if not login_id or provider.get_pending_auth(login_id) is None:
            return HTMLResponse(
                "<h3>Authorization session expired or invalid. Restart sign-in from Claude.</h3>",
                status_code=400,
            )
        return HTMLResponse(render_login_html(login_id))

    @mcp.custom_route("/login", methods=["POST"])
    async def login_post(request: Request) -> Response:
        ip = _client_ip(request)
        form = await request.form()
        login_id = str(form.get("id") or "").strip()
        password = str(form.get("password") or "")
        totp_code = str(form.get("totp") or "").strip()

        if not login_id or provider.get_pending_auth(login_id) is None:
            return HTMLResponse(
                "<h3>Authorization session expired or invalid. Restart sign-in from Claude.</h3>",
                status_code=400,
            )
        if not provider.check_rate_limit(ip):
            audit.log(tool="oauth_login", args_summary=f"ip={ip} rate_limited", ok=False, exit_code=429)
            return HTMLResponse(
                render_login_html(login_id, "Too many failed attempts. Wait a minute and try again."),
                status_code=429,
            )
        if not provider.verify_credentials(password, totp_code):
            provider.record_login_failure(ip)
            audit.log(tool="oauth_login", args_summary=f"ip={ip} auth_failed", ok=False, exit_code=401)
            return HTMLResponse(
                render_login_html(login_id, "Invalid password or 6-digit code."),
                status_code=401,
            )
        redirect_url = provider.complete_pending_auth(login_id)
        if not redirect_url:
            return HTMLResponse(
                "<h3>Authorization session expired. Restart sign-in from Claude.</h3>",
                status_code=400,
            )
        audit.log(tool="oauth_login", args_summary=f"ip={ip} authorized", ok=True, exit_code=0)
        return RedirectResponse(url=redirect_url, status_code=302)

    @mcp.custom_route("/transfer/{token}", methods=["GET"])
    async def transfer_download(request: Request) -> Response:
        token = request.path_params["token"]
        file_path = provider.consume_transfer_token(token, "download")
        if not file_path:
            return JSONResponse({"error": "Invalid, expired, or already-used transfer token."}, status_code=403)
        p = Path(file_path)
        if not p.exists() or not p.is_file():
            return JSONResponse({"error": "Target file not found."}, status_code=404)
        return FileResponse(str(p), filename=p.name)

    @mcp.custom_route("/transfer/{token}", methods=["PUT", "POST"])
    async def transfer_upload(request: Request) -> Response:
        token = request.path_params["token"]
        file_path = provider.consume_transfer_token(token, "upload")
        if not file_path:
            return JSONResponse({"error": "Invalid, expired, or already-used transfer token."}, status_code=403)
        dest = Path(file_path)
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_name(f".{dest.name}.upload-{uuid.uuid4().hex[:8]}")
        total = 0
        try:
            with tmp.open("wb") as fh:
                async for chunk in request.stream():
                    fh.write(chunk)
                    total += len(chunk)
            os.replace(tmp, dest)
        except Exception as exc:
            tmp.unlink(missing_ok=True)
            return JSONResponse({"error": f"Upload failed: {exc}"}, status_code=500)
        return JSONResponse({"ok": True, "path": str(dest), "bytes_written": total})

    # Attach transport security settings via streamable_http_app builder.
    mcp._harrbor_transport_security = TransportSecuritySettings(  # type: ignore[attr-defined]
        enable_dns_rebinding_protection=True,
        allowed_hosts=allowed_hosts,
        allowed_origins=allowed_origins,
    )
    return mcp, provider, audit


def build_asgi_app(
    **kwargs: Any,
) -> Starlette:
    mcp, _provider, _audit = create_mcp_server(**kwargs)
    return mcp.streamable_http_app(
        streamable_http_path="/mcp",
        max_request_body_size=12 * 1024 * 1024,
        transport_security=getattr(mcp, "_harrbor_transport_security"),
    )


def create_default_app() -> Starlette:
    return build_asgi_app()


if __name__ == "__main__":
    import uvicorn

    host = os.environ.get("HARRBOR_MCP_HOST", "127.0.0.1")
    port = int(os.environ.get("HARRBOR_MCP_PORT", "8090"))
    uvicorn.run(create_default_app(), host=host, port=port, proxy_headers=True)
