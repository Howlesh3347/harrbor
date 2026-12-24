"""The entrance past Cloudflare serves Immich only."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "server/direct"
caddy = re.sub(r"#.*", "", (ROOT / "Caddyfile").read_text())
compose = (ROOT / "docker-compose.yml").read_text()

sites = re.findall(r"^(\S.*?)\s*\{$", caddy, re.M)
assert sites == ["immich.harrbor.com"], f"only Immich may be reached directly, not {sites}"
assert re.findall(r"reverse_proxy (.+)", caddy) == ["immich_migrated-immich-1:2283"]
assert "admin off" in caddy
assert re.findall(r"^      - (\S*\d+:\d+)$", compose, re.M) == ["443:443"], "one open port"
assert "docker.sock" not in compose and "network_mode" not in compose
assert "mem_limit:" in compose and "cap_drop:" in compose
print("Direct entrance OK")
