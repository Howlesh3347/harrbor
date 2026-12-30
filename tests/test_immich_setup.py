"""Immich: originals on Drive, the live database and thumbnails on the server, all backed up."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
compose = (ROOT / "server/runtipi/user-config/migrated/immich/docker-compose.yml").read_text()
unit = (ROOT / "server/immich/rclone-immich.service").read_text()
backup = (ROOT / "server/backups/nightly-backup.sh").read_text()

location = re.search(r"IMMICH_MEDIA_LOCATION: (\S+)", compose).group(1)
volumes = dict(line.split(":")[::-1] for line in re.findall(r"^      - (/\S+:/\S+)$", compose, re.M))
assert volumes.pop(location) == "/mnt/immich", "originals belong on Google Drive"
assert set(volumes) == {f"{location}/{d}" for d in ("upload", "thumbs", "encoded-video", "profile")}, (
    "originals (library) and database copies (backups) must not stay on the server"
)
assert all(path.startswith("/opt/harrbor/immich/") for path in volumes.values())
assert "image:" not in compose, "versions come from the store"
assert 'IMMICH_MACHINE_LEARNING_ENABLED: "false"' in compose, "it would look for a service that is off"
assert "ports:" not in compose
for service in ("immich", "immich-redis", "immich-db"):
    block = re.search(rf"^  {service}:\n((?:    .*\n|\n)+)", compose, re.M).group(1)
    assert "mem_limit:" in block, f"{service} needs a limit"
assert "mem_limit: 4g" in compose, "with 2 GB it was killed in the middle of 100 megapixel pictures"

assert "gdrive-crypt:Personal-Harrbor/Immich /mnt/immich" in unit, "Drive files stay encrypted"
assert "--vfs-cache-mode=full" in unit and "docker restart" in unit
assert "/mnt/backup-ro/personal \\" in backup and "rclone-immich.service \\" in backup
assert "--exclude='/opt/harrbor/runtipi/app-data/migrated/immich/data/db'" in backup, (
    "a live Postgres folder is not a usable backup"
)
assert "/opt/harrbor/immich/upload \\" in backup, "uploads still waiting for Drive are originals too"
defaults = (ROOT / "server/immich/defaults.sh").read_text()
assert '"storageTemplate":{"enabled":true' in defaults, "it is what moves uploads to Drive"
assert '"thumbnailGeneration":{"concurrency":1}' in defaults, "two large pictures at once fill its memory"
print("Immich setup OK")
