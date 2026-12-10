#!/usr/bin/env python3
"""Verify zero leaked tokens, private keys, or secret files exist in the kit / repo tree."""

import os
import re
import sys

KIT = os.path.abspath(os.environ.get("SCAN_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SKIP_DIRS = {".git", "node_modules", "__pycache__", ".gradle", "build", "dist", "venv", ".venv"}
SKIP_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".ico", ".gif", ".exe", ".apk", ".zip", ".xpi", ".db", ".so", ".dll", ".jar"}
FORBIDDEN_NAMES = {"settings.json", ".env", "server-kit.conf", "router-secret"}

PATTERNS = [
    ("umbrel MCP bearer token", re.compile(r"umbrelmcp_[0-9a-f]{16,}(?:_[0-9a-f]{16,})?")),
    ("GitHub classic/fine token", re.compile(r"(?:ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})")),
    ("live Foto Scale capture token", re.compile(r"fs_[0-9a-f]{32,}")),
    ("private key block", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
    ("AWS access key", re.compile(r"AKIA[0-9A-Z]{16}")),
]


def scan(root):
    hits = []
    for cur, dirs, files in os.walk(root):
        dirs[:] = [d for d in sorted(dirs) if d not in SKIP_DIRS]
        for fn in sorted(files):
            full = os.path.join(cur, fn)
            rel = os.path.relpath(full, root)
            if fn in FORBIDDEN_NAMES and not rel.endswith(os.path.join("extension", "config.json")):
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
    found = scan(KIT)
    if found:
        for h in found:
            print("SECRET SCAN FAIL:", h, file=sys.stderr)
        sys.exit(1)
    print("Secret scan OK on", KIT)
