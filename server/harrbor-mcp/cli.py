"""Management CLI for Harrbor MCP (interactive auth setup, token revocation, status)."""

from __future__ import annotations

import argparse
import getpass
import os
import sys
from pathlib import Path

import pyotp
import qrcode

from auth import HarrborOAuthProvider, load_master_key


def _load_env_file(env_path: Path) -> None:
    if not env_path.exists():
        return
    for raw in env_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def _get_provider() -> HarrborOAuthProvider:
    _load_env_file(Path("/opt/harrbor/harrbor-mcp/.env"))
    db_path = Path(os.environ.get("HARRBOR_MCP_DB_FILE", "/opt/harrbor/harrbor-mcp/data/mcp.db"))
    public_url = os.environ.get("HARRBOR_MCP_PUBLIC_URL", "https://mcp.harrbor.com")
    master_key = load_master_key()
    if not master_key:
        raise SystemExit("ERROR: HARRBOR_MCP_MASTER_KEY is not set. Check /opt/harrbor/harrbor-mcp/.env.")
    return HarrborOAuthProvider(db_path=db_path, public_url=public_url, master_key=master_key)


def cmd_setup_auth() -> int:
    provider = _get_provider()
    print("=== Harrbor MCP Login Setup ===")
    print("Set the single-user password and scan the TOTP QR code with your authenticator app.")
    while True:
        pw1 = getpass.getpass("New password (min 12 chars): ")
        if len(pw1) < 12:
            print("Password must be at least 12 characters.")
            continue
        pw2 = getpass.getpass("Confirm password: ")
        if pw1 != pw2:
            print("Passwords do not match.")
            continue
        break

    secret = pyotp.random_base32()
    uri = pyotp.TOTP(secret).provisioning_uri(name="Howlesh", issuer_name="Harrbor MCP")

    print("\nScan this QR code in your authenticator app (Google Authenticator, Aegis, Bitwarden):\n")
    qr = qrcode.QRCode(border=1)
    qr.add_data(uri)
    qr.make(fit=True)
    qr.print_ascii(invert=True)
    print(f"\nManual entry secret: {secret}\n")

    totp = pyotp.TOTP(secret)
    for attempt in range(3):
        code = input("Enter the 6-digit code from your app to confirm: ").strip()
        if totp.verify(code, valid_window=1):
            provider.set_credentials(pw1, secret)
            print("Auth configured successfully (password hashed with scrypt, TOTP encrypted at rest).")
            return 0
        print(f"Invalid code ({attempt + 1}/3). Try again.")
    print("Setup aborted — credentials were NOT saved.")
    return 1


def cmd_revoke_all() -> int:
    provider = _get_provider()
    counts = provider.revoke_all_tokens()
    print("Revoked all Harrbor MCP tokens and pending logins:")
    for k, v in counts.items():
        print(f"  {k}: {v}")
    return 0


def cmd_status() -> int:
    provider = _get_provider()
    info = provider.status_summary()
    for k, v in info.items():
        print(f"{k}: {v}")
    return 0


def cmd_create_token(label: str, hours: int) -> int:
    from datetime import datetime, timezone

    provider = _get_provider()
    res = provider.create_connection_token(label=label, ttl_hours=hours)
    exp = datetime.fromtimestamp(res["expires_at"], tz=timezone.utc).isoformat()
    print(f"id: {res['id']}")
    print(f"label: {res['label']}")
    print(f"expires_at: {exp}")
    print(f"token: {res['token']}")
    print(f"header: Authorization: Bearer {res['token']}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Harrbor MCP management CLI")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("setup-auth", help="Interactively set password and scan TOTP QR")
    sub.add_parser("revoke-all", help="Revoke all access tokens, refresh tokens, codes, and transfer URLs")
    sub.add_parser("status", help="Show auth configuration and active token counts")
    ct = sub.add_parser("create-token", help="Generate a direct Bearer connection token for /mcp")
    ct.add_argument("--label", default="CLI token", help="Human-readable label (max 60 chars)")
    ct.add_argument("--hours", type=int, default=24, help="Token lifetime in hours (1..720)")
    args = parser.parse_args()
    if args.command == "setup-auth":
        return cmd_setup_auth()
    if args.command == "revoke-all":
        return cmd_revoke_all()
    if args.command == "status":
        return cmd_status()
    if args.command == "create-token":
        return cmd_create_token(label=args.label, hours=args.hours)
    return 2


if __name__ == "__main__":
    sys.exit(main())
