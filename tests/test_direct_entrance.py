"""The entrance past Cloudflare serves few names, each behind a sign-in."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "server/direct"
caddy = re.sub(r"#.*", "", (ROOT / "Caddyfile").read_text())
compose = (ROOT / "docker-compose.yml").read_text()

sites = {}
for names, body in re.findall(r"^([a-z][^{\n]*?)\s*\{\n(.*?)^\}", caddy, re.M | re.S):
    for name in names.split(", "):
        sites[name] = re.findall(r"reverse_proxy (\S+)", body)
ROUTER = ["https://runtipi-reverse-proxy:443"]
assert sites == {
    "immich.harrbor.com": ["immich_migrated-immich-1:2283"],
    "foto-scale.harrbor.com": ROUTER,
    "wealthfolio.harrbor.com": ROUTER,
    "api.harrbor.com": ["harrbor-api:8080"],
}, f"only Immich and Harrbor itself may be reached without the Runtipi sign-in: {sites}"
api = caddy[caddy.index("api.harrbor.com") :]
assert "header_up -Cf-*" in api, "a faked address would get round the password limit"
assert "header_up X-Forwarded-For {remote_host}" in api
assert "admin off" in caddy
assert "insecure_skip_verify" not in caddy
assert re.findall(r"^      - (\S*\d+:\d+)$", compose, re.M) == ["443:443"], "one open port"
assert "docker.sock" not in compose and "network_mode" not in compose
assert "mem_limit:" in compose and "cap_drop:" in compose

# The router believes forwarded details only from the tunnel on the host.
print("Direct entrance OK")
