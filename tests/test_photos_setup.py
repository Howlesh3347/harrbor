"""Photos: its pictures on Drive, its worker without a way in, and both backed up."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
compose = (ROOT / "server/harrbor-api/docker-compose.yml").read_text()
unit = (ROOT / "server/photos/rclone-photos.service").read_text()
setup = (ROOT / "server/photos/setup.sh").read_text()
backup = (ROOT / "server/backups/nightly-backup.sh").read_text()

worker = compose.split("\n  photos-worker:\n")[1].split("\n\n")[0]
assert re.search(r"image: ghcr\.io/howlesh3347/photos-worker:\d+\.\d+\.\d+\n", worker), "a certain version"
assert "ports:" not in worker and "networks:" not in worker, "only harrbor-api reaches it"
assert "mem_limit:" in worker and "cpus:" in worker, "it must leave room for the rest"
assert "container_name: harrbor-photos-worker\n" in worker
assert 'URL = "http://harrbor-photos-worker:8765"' in (ROOT / "server/harrbor-api/worker.py").read_text()

ignored = (ROOT / "server/harrbor-api/.dockerignore").read_text().split()
assert {"data", "worker", ".env*"} <= set(ignored), "the image must not hold what belongs to the server"

# The mount comes and goes below the folder the container sees.
assert "- /mnt/harrbor-photos:/photos:rw,rslave" in compose
assert "Personal-Harrbor/Photos /mnt/harrbor-photos/library" in unit
assert "--allow-non-empty" not in unit, "never over pictures that were written beside Drive"
mark = re.search(r'^MARK = "(.*)"', (ROOT / "server/harrbor-api/own_library.py").read_text(), re.M).group(1)
assert f"/{mark}" in setup

assert "/mnt/backup-ro/personal" in backup, "the originals"
assert "$DATA_DIR/library/photos.db" in backup and "worker/jobs.db" in backup, "clean copies of live databases"
assert "rclone-photos.service \\" in backup
print("Photos setup OK")
