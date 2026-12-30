"""Immich: originals on Drive, the live database and thumbnails on the server, all backed up."""

import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
compose = (ROOT / "server/runtipi/user-config/migrated/immich/docker-compose.yml").read_text()
unit = (ROOT / "server/immich/rclone-immich.service").read_text()
backup = (ROOT / "server/backups/nightly-backup.sh").read_text()

location = re.search(r"IMMICH_MEDIA_LOCATION: (\S+)", compose).group(1)
volumes = dict(line.split(":")[::-1] for line in re.findall(r"^      - (/\S+:/\S+)(?<!:ro)$", compose, re.M))
assert volumes.pop("/drive") == "/mnt/immich", "originals belong on Google Drive"
assert volumes.pop(location) == "/opt/harrbor/immich/root"
assert not any(inside.startswith("/drive/") for inside in volumes), "a mount inside the Drive folder gets lost"
setup = (ROOT / "server/immich/setup.sh").read_text()
for name in ("library", "backups"):
    assert f"ln -sfn /drive/{name} /opt/harrbor/immich/root/{name}\n" in setup
assert "- /opt/harrbor/immich/web:/harrbor:ro\n" in compose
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

# Compare, in Immich's own page.
assert 'command: ["sh /harrbor/add.sh; exec start.sh"]' in compose, "Immich has to start whatever add.sh does"
web = ROOT / "server/immich/web"
script = (web / "compare.js").read_text()
assert "http://" not in script.replace("http://www.w3.org/2000/svg", "") and "https://" not in script, "nothing from elsewhere"
assert "innerHTML" not in script, "file names are text"
for method in ("POST", "PUT", "DELETE"):
    assert method not in script, "it only looks"
with tempfile.TemporaryDirectory() as folder:
    www = Path(folder)
    page = "<!doctype html>\n<html>\n  <head>\n    <title>x</title>\n  </head>\n  <body></body>\n</html>\n"
    (www / "index.html").write_text(page)
    (www / "index.html.br").write_text("packed")
    for _ in range(2):
        subprocess.run(["sh", web / "add.sh", www], check=True)
    now = (www / "index.html").read_text()
    assert now.count("harrbor-compare.js?v=") == 1, "once, however often Immich starts"
    assert now.replace(re.search(r".*harrbor-compare.*\n", now)[0], "") == page, "the rest of the page is as it was"
    assert not (www / "index.html.br").exists() and (www / "harrbor-compare.js").read_text() == script
    # A page that looks different is left alone, and Immich still starts.
    (www / "index.html").write_text("<html>new</html>")
    subprocess.run(["sh", web / "add.sh", www], check=True)
    assert (www / "index.html").read_text() == "<html>new</html>"
    subprocess.run(["sh", web / "add.sh", www / "missing"], check=True)
print("Immich setup OK")
