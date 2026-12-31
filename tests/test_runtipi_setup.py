"""Runtipi must stay private to the server, limited in memory, and backed up."""

import ipaddress
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
compose = (ROOT / "server/runtipi/user-config/tipi-compose.yml").read_text()
backup = (ROOT / "server/backups/nightly-backup.sh").read_text()

ports = re.findall(r"^\s+- (\S*\d+:\d+)\s*$", compose, re.M)
assert ports, "no ports listed"
for port in ports:
    assert port.startswith("127.0.0.1:"), f"{port} would be open to the network"
assert "ports: !override" in compose, "without !override the public ports stay"
services = re.findall(r"^  (runtipi[\w-]*):", compose, re.M)
assert set(services) == {"runtipi", "runtipi-db", "runtipi-queue", "runtipi-reverse-proxy"}
assert compose.count("mem_limit:") == len(services), "every service needs a limit"
assert "pg_dump -U tipi tipi" in backup and "/opt/harrbor/runtipi \\" in backup
assert "wealthfolio/data/profiles/*/app.db" in backup, "a live database needs a clean copy"
settings = json.loads((ROOT / "server/runtipi/trusted-proxy.json").read_text())
trusted = settings["trustedProxyIps"]
assert isinstance(trusted, str), "a list stops Runtipi from starting"
for entry in trusted.split(","):
    network = ipaddress.ip_network(entry.strip())
    assert network.is_private and network.num_addresses == 1, f"{entry} trusts too much"
routes = (ROOT / "server/runtipi/harrbor-routes.yml").read_text()
rules = dict(re.findall(r"^    ([\w-]+):\n      rule: \"(.*)\"", routes, re.M))
assert set(rules) == {"harrbor-retired-worker", "photos-extension", "runtipi-page"}, "a route here may skip the sign-in"
# Harrbor is asked before any app opens, and before Runtipi's own page.
check = "http://harrbor-api:8080/sign-in/check"
assert f"RUNTIPI_FORWARD_AUTH_URL={check}\n" in (ROOT / "server/runtipi/harrbor.env").read_text()
page = re.search(r"^    runtipi-page:\n(?:      .*\n)+", routes, re.M).group(0)
assert "- harrbor-sign-in" in page, "Runtipi's page needs the password and code"
assert rules["runtipi-page"] == "Host(`harrbor.com`) || Host(`runtipi.harrbor.com`)"
assert f'address: "{check}"' in routes and "trustForwardHeader: false" in routes
old = rules["harrbor-retired-worker"]
assert old.startswith("Host(`harrbor.com`) && (Path(") and "PathPrefix" not in old, (
    "only the old script's exact addresses may skip Runtipi"
)
# harrbor-api asks for the token of the extension on everything under this path (its own tests).
assert rules["photos-extension"] == "Host(`foto-scale.harrbor.com`) && PathPrefix(`/api/ext/`)"
assert "path: /retired-worker.js" in routes
print("Runtipi setup OK")
