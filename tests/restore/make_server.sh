#!/usr/bin/env bash
# Makes a small copy of the live server from this repository, puts known things
# in it and runs the real nightly backup. For GitHub's machines only.
#   sudo tests/restore/make_server.sh <folder for the backup>
set -euxo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "Only on GitHub."; exit 1; }
OUT=$1
SOURCE=$(cd "$(dirname "$0")/../.." && pwd)
H=/opt/harrbor
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy restic rclone fuse3 python3-venv unzip
id ubuntu || useradd -m -s /bin/bash -U ubuntu
usermod -aG docker ubuntu
echo 'ubuntu ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/91-test
install -d -o ubuntu -g ubuntu $H $H/bin $H/backups $H/harrbor-mcp/data $H/harrbor-mcp/ctl $H/runtipi
# Ubuntu's own rclone cannot be read by the backup, so the newer one is used.
case "$(uname -m)" in x86_64) kind=amd64 ;; *) kind=arm64 ;; esac
curl -fsSL -o /tmp/rclone.zip "https://downloads.rclone.org/v1.76.1/rclone-v1.76.1-linux-$kind.zip"
unzip -qo /tmp/rclone.zip -d /tmp
install -m 755 /tmp/rclone-v1.76.1-linux-$kind/rclone $H/bin/rclone

# "Google Drive": a folder, behind the same name.
install -d -o ubuntu -g ubuntu /srv/drive/Personal-Harrbor/Photos/2026/12 /srv/drive/Work-Nextcloud /srv/drive/Work-Nextcloud-Data/Users
install -d -o ubuntu -g ubuntu /home/ubuntu/.config/rclone /mnt/gdrive /mnt/work /mnt/work/data /mnt/harrbor-photos \
  /mnt/harrbor-photos/library /mnt/backup-ro/personal /var/cache/rclone-photos /var/cache/rclone-work
printf '[gdrive-crypt]\ntype = alias\nremote = /srv/drive\n' >/home/ubuntu/.config/rclone/rclone.conf
chown ubuntu:ubuntu /home/ubuntu/.config/rclone/rclone.conf
touch /srv/drive/Personal-Harrbor/Photos/.harrbor-photos
echo "a picture" >/srv/drive/Personal-Harrbor/Photos/2026/12/one.jpg
echo "a file of Harrbor" >/srv/drive/Personal-Harrbor/note.txt
chown -R ubuntu:ubuntu /srv/drive
echo user_allow_other >>/etc/fuse.conf
cp "$SOURCE"/server/backups/rclone-*.service "$SOURCE"/server/photos/rclone-photos.service "$SOURCE"/server/nextcloud-work/rclone-work-data.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now rclone-gdrive rclone-backup-personal rclone-photos rclone-work-data

# The team's Nextcloud, with someone's file on "Drive".
cp -R "$SOURCE/server/nextcloud-work" $H/nextcloud-work
cd $H/nextcloud-work
install -d onlyoffice/strata-plugin onlyoffice/fonts
cat >.env <<ENV
MYSQL_ROOT_PASSWORD=test-root
MYSQL_PASSWORD=test-db
NEXTCLOUD_ADMIN_USER=admin
NEXTCLOUD_ADMIN_PASSWORD=Test-Admin-9183
ONLYOFFICE_JWT_SECRET=test-office-secret-0123456789abcdef
ENV
docker compose up -d
for _ in $(seq 100); do curl -fsS http://127.0.0.1:8081/status.php | grep '"installed":true' && break; sleep 5; done
occ() { docker exec -u www-data -e OC_PASS=Test-Person-5521 harrbor-nextcloud-work php occ "$@"; }
occ user:add --password-from-env colleague
curl -fsS -u colleague:Test-Person-5521 -T "$SOURCE/README.md" http://127.0.0.1:8081/remote.php/dav/files/colleague/report.md
occ config:system:set localstorage.allowsymlinks --type=boolean --value=true
occ config:system:set overwritehost --value=team.example
occ config:system:set overwriteprotocol --value=https
install -m 755 "$SOURCE"/server/nextcloud-work/*.sh /usr/local/bin/
cp "$SOURCE"/server/nextcloud-work/cron/* /etc/cron.d/
find html/data/colleague html/data/admin -exec touch -d '1 hour ago' {} +
/usr/local/bin/nextcloud-work-users-to-drive.sh
test -L html/data/colleague
# The one part of Strata that depends on the processor.
install -d -o 33 -g 33 html/data/strata-python
pip3 install -q --no-deps --break-system-packages --target html/data/strata-python pymupdf
chown -R 33:33 html/data/strata-python

# The engine of the server apps.
cp -R "$SOURCE"/server/runtipi/. $H/runtipi/
cd $H/runtipi
chown -R ubuntu:ubuntu .
arch=$(uname -m)
echo v4.13.0 >VERSION
curl -fsSL "https://github.com/runtipi/runtipi/releases/download/v4.13.0/runtipi-cli-linux-$arch.tar.gz" | tar xz
[ -e runtipi-cli ] || mv "$(find . -maxdepth 2 -name 'runtipi-cli*' -type f | head -1)" runtipi-cli
install -d .docker/cli-plugins
curl -fsSL -o .docker/cli-plugins/docker-compose "https://github.com/docker/compose/releases/download/v5.8.1/docker-compose-linux-$arch"
chmod +x runtipi-cli tipi .docker/cli-plugins/docker-compose
./tipi start --env-file ./harrbor.env
docker exec runtipi-db psql -U tipi tipi -c "CREATE TABLE restore_test (word text)" -c "INSERT INTO restore_test VALUES ('still here')"

# Harrbor, with one picture in its library.
cp -R "$SOURCE/server/harrbor-api" $H/harrbor-api
cd $H/harrbor-api
printf 'HARRBOR_API_TOKEN=test-token-for-the-restore-check\nHARRBOR_SETTINGS_FILE=/data/settings.json\n' >.env
install -d data worker
install -d -m 700 data/worker
chown -R ubuntu:ubuntu .
docker pull -q ghcr.io/howlesh3347/photos-worker:0.7.1 || docker build -q -t ghcr.io/howlesh3347/photos-worker:0.7.1 "$SOURCE/server/photos-worker"
docker compose up -d --build
for _ in $(seq 40); do curl -fsS http://127.0.0.1:8080/health && break; sleep 3; done
docker exec -i harrbor-api python - <<'PY'
from pathlib import Path
from own_library import OwnLibrary
library = OwnLibrary(folder=Path("/photos/library"), data=Path("/data/library"))
library.change(("INSERT INTO pictures (id, path, name, sha1, bytes, width, height, taken, added, version) VALUES (?,?,?,?,?,?,?,?,?,?)",
                ("one", "2026/12/one.jpg", "one.jpg", "x", 10, 1, 1, 0, 0.0, "1")))
PY
cp -R "$SOURCE"/server/harrbor-mcp/. $H/harrbor-mcp/
printf 'HARRBOR_MCP_PUBLIC_URL=http://localhost:8090\nHARRBOR_MCP_DB_FILE=%s/mcp.db\nHARRBOR_MCP_AUDIT_LOG=%s/audit.log\nHARRBOR_MCP_JOBS_DIR=%s/jobs\nHARRBOR_MCP_MASTER_KEY=%s\n' \
  $H/harrbor-mcp/data $H/harrbor-mcp/data $H/harrbor-mcp/data "$(head -c 32 /dev/urandom | base64 | tr '+/' '-_')" >$H/harrbor-mcp/.env
chown -R ubuntu:ubuntu $H/harrbor-mcp
cp -R "$SOURCE/server/cloudflared" "$SOURCE/server/direct" $H/
echo 'CLOUDFLARE_TUNNEL_TOKEN=not-a-real-one' >$H/cloudflared/.env

# The real nightly backup.
install -d -o ubuntu -g ubuntu "$OUT"
install -m 755 "$SOURCE"/server/backups/*.sh $H/backups/
printf 'RESTIC_REPOSITORY=%s\nRESTIC_PASSWORD=test-backup-password\n' "$OUT" >$H/backups/.env
chown -R ubuntu:ubuntu $H/backups $H/bin
printf '0 3 * * * /opt/harrbor/backups/nightly-backup.sh\n1 1 1 1 * true # strata-test\n' | crontab -u ubuntu -
sudo -u ubuntu env RESTIC_PASSWORD=test-backup-password restic init -r "$OUT"
sudo -u ubuntu $H/backups/nightly-backup.sh
# Every file was read.
python3 -c "import json; s = json.load(open('$H/harrbor-api/data/backup_status.json')); assert s['last_status'] == 'ok' and not s['last_error'], s"
chmod -R a+rX "$OUT"
