"""Runtipi must stay private to the server, limited in memory, and backed up."""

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
print("Runtipi setup OK")
