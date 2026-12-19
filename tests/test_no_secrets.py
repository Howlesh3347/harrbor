#!/usr/bin/env python3
"""Verify zero leaked tokens, private keys, or secret files exist in the repository."""

import fnmatch
import os
import re
import sys

ROOT = os.path.abspath(
    os.environ.get("SCAN_ROOT")
    or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
)

SKIP_DIRS = {
    ".git",
    ".dart_tool",
    "node_modules",
    "__pycache__",
    ".gradle",
    "build",
    "dist",
    "venv",
    ".venv",
}

SKIP_EXTS = {
    ".png",
    ".jpg",
    ".jpeg",
    ".webp",
    ".ico",
    ".gif",
    ".exe",
    ".apk",
    ".aab",
    ".ipa",
    ".zip",
    ".xpi",
    ".db",
    ".so",
    ".dll",
    ".jar",
    ".ttf",
    ".otf",
}

FORBIDDEN_NAMES = {
    "settings.json",
    ".env",
    "server-kit.conf",
    "router-secret",
    "key.properties",
    "google-services.json",
    "GoogleService-Info.plist",
    "service-account.json",
}

FORBIDDEN_GLOBS = (
    "*.jks",
    "*.keystore",
    "client_secret*.json",
    "service-account*.json",
    ".env.*",
)

PATTERNS = [
    ("umbrel MCP bearer token", re.compile(r"umbrelmcp_[0-9a-f]{16,}(?:_[0-9a-f]{16,})?")),
    ("GitHub classic/fine token", re.compile(r"(?:ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})")),
    ("live Foto Scale capture token", re.compile(r"fs_[0-9a-f]{32,}")),
    ("private key block", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
    ("AWS access key", re.compile(r"AKIA[0-9A-Z]{16}")),
    ("Telegram bot token", re.compile(r"\b\d{8,10}:[A-Za-z0-9_-]{35}\b")),
    ("Google OAuth access token", re.compile(r"ya29\.[0-9A-Za-z\-_]+")),
]


def is_forbidden_name(filename):
    if filename == ".env.example":
        return False
    if filename in FORBIDDEN_NAMES:
        return True
    return any(fnmatch.fnmatch(filename, pat) for pat in FORBIDDEN_GLOBS)


def scan(root):
    hits = []
    for cur, dirs, files in os.walk(root):
        dirs[:] = [d for d in sorted(dirs) if d not in SKIP_DIRS]
        for fn in sorted(files):
            full = os.path.join(cur, fn)
            rel = os.path.relpath(full, root)
            if is_forbidden_name(fn):
                hits.append(f"forbidden secret filename: {rel}")
                continue
            ext = os.path.splitext(fn)[1].lower()
            if ext in SKIP_EXTS:
                continue
            try:
                with open(full, "rb") as fp:
                    raw = fp.read(2 * 1024 * 1024)
            except OSError:
                continue
            if b"\x00" in raw:
                continue
            text = raw.decode("utf-8", errors="replace")
            for label, rx in PATTERNS:
                if rx.search(text):
                    hits.append(f"{label} found in {rel}")
    return hits


if __name__ == "__main__":
    found = scan(ROOT)
    if found:
        for h in found:
            print("SECRET SCAN FAIL:", h, file=sys.stderr)
        sys.exit(1)
    print("Secret scan OK on", ROOT)
