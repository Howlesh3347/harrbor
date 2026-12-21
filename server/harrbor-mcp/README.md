# Harrbor MCP (`harrbor-mcp`)

Single remote MCP server for `harrbor-oci`, built with the official MCP Python SDK (`mcp==2.4.0`, Streamable HTTP at `/mcp`, OAuth 2.1 Authorization Code + PKCE + Dynamic Client Registration + RFC 9728/8414 discovery).

Runs directly on the host as systemd service **`harrbor-mcp`** under user `ubuntu`, bound strictly to `127.0.0.1:8090`, exposed only via Cloudflare Tunnel (`https://mcp.harrbor.com/mcp`, `--protocol http2`).

## Security Model
- **Single user:** Password (`scrypt`) + 6-digit TOTP (`pyotp`, secret Fernet-encrypted at rest with `HARRBOR_MCP_MASTER_KEY` from `/opt/harrbor/harrbor-mcp/.env`, `chmod 600`).
- **Short-lived tokens:** Access tokens expire after **1 hour**, refresh tokens after **30 days**. All auth codes, access tokens, refresh tokens, and file-transfer tokens are stored exclusively as **SHA-256 hashes** in SQLite.
- **No Cloudflare Access / bot challenges:** `claude.ai` connects from Anthropic's servers using OAuth 2.1 directly.
- **Audit logging:** Every tool call is appended to `/var/log/harrbor-mcp/audit.log` (timestamp, tool, short argument summary, ok, exit code, duration — never file contents, env values, or secrets), rotated daily (30 days) via logrotate.

## Kill Switch & Token Revocation

```bash
# Immediate kill switch (stops the server immediately):
sudo systemctl stop harrbor-mcp

# Re-enable later:
sudo systemctl start harrbor-mcp

# Revoke ALL issued access tokens, refresh tokens, auth codes, and transfer URLs:
/opt/harrbor/harrbor-mcp/.venv/bin/python /opt/harrbor/harrbor-mcp/cli.py revoke-all

# Inspect auth & token counts:
/opt/harrbor/harrbor-mcp/.venv/bin/python /opt/harrbor/harrbor-mcp/cli.py status

# Generate a direct Bearer connection token (for CLI / custom MCP clients):
/opt/harrbor/harrbor-mcp/.venv/bin/python /opt/harrbor/harrbor-mcp/cli.py create-token --label "CLI" --hours 24
```

## In-App Control Daemon (`harrbor-mcp-ctl`)
`harrbor-mcp-ctl.service` runs separately as user `ubuntu` and listens on `/opt/harrbor/harrbor-mcp/ctl/mcp-ctl.sock` (mounted into `harrbor-api` at `/mcp-ctl`). It accepts only 6 allowlisted actions (`status`, `start`, `stop`, `revoke_all`, `create_token`, `revoke_token`) so Harrbor Settings → System → **Remote Access (MCP)** can monitor status/audit logs, generate/revoke connection tokens, and trigger the kill switch even while `harrbor-mcp` is stopped.

## First-Time Interactive Setup (Run on `harrbor-oci`)

```bash
# 1. Set your password and scan the TOTP QR code:
/opt/harrbor/harrbor-mcp/.venv/bin/python /opt/harrbor/harrbor-mcp/cli.py setup-auth

# 2. In Cloudflare Zero Trust > Networks > Tunnels > Public Hostname:
#    Add: mcp.harrbor.com -> HTTP -> 127.0.0.1:8090
#    (Leave Access / bot challenges OFF.)

# 3. In claude.ai > Settings > Connectors > Add custom connector:
#    URL: https://mcp.harrbor.com/mcp
#    Sign in with your password and 6-digit TOTP code.
```

## Tools
- `run` — Execute shell command (`timeout_seconds` up to 1800, stdout/stderr capped at 1 MB each with truncation note).
- `run_background`, `job_status`, `job_output`, `job_kill` — Long-running detached builds & tests.
- `read_file` (offset/length, text/base64, up to 5 MB), `write_file` (mkdir, mode, atomic replace), `edit_file` (unique exact replace), `list_dir` (depth 1..5), `stat`.
- `file_transfer` — Short-lived (15 min) one-time HTTPS upload/download URLs via `https://mcp.harrbor.com/transfer/<token>`.
- `system_info` — OS, CPU, RAM, disk, `docker ps`, and systemd status of `harrbor-mcp` & `rclone-gdrive`.

## Tests

```bash
cd /opt/harrbor/harrbor-mcp
.venv/bin/pytest -v
```
