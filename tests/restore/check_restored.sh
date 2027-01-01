#!/usr/bin/env bash
# Looks for the known things of make_server.sh on the restored server.
#   sudo tests/restore/check_restored.sh trial|real
set -euxo pipefail
must_not() { if "$@"; then echo "should not be so: $*"; exit 1; fi; }
H=/opt/harrbor
host=(); [ "$1" = trial ] || host=(-H "Host: localhost")
# Someone signs in with the old password and has the same file.
curl -fsS "${host[@]}" -u colleague:Test-Person-5521 http://127.0.0.1:8081/remote.php/dav/files/colleague/report.md | cmp - "$(dirname "$0")/../../README.md"
docker exec runtipi-db psql -U tipi tipi -Atc "SELECT word FROM restore_test" | grep -x "still here"
test "$(python3 -c "import sqlite3; print(sqlite3.connect('file:$H/harrbor-api/data/library/photos.db?mode=ro', uri=True).execute('SELECT count(*) FROM pictures').fetchone()[0])")" = 1
grep -x "a file of Harrbor" /mnt/gdrive/Personal-Harrbor/note.txt
docker exec harrbor-api test -f /photos/library/2026/12/one.jpg
docker exec harrbor-nextcloud-work sh -c 'PYTHONPATH=/var/www/html/data/strata-python python3 -c "import pymupdf; pymupdf.open().new_page()"'
systemctl is-active harrbor-mcp harrbor-mcp-ctl
docker exec harrbor-photos-worker curl -fsS http://127.0.0.1:8765/api/health
address=$(docker exec -u www-data harrbor-nextcloud-work php occ config:system:get overwritehost)
must_not grep -rq --exclude-dir=source test-backup-password /var/log/harrbor-restore.log /var/lib/harrbor-restore
if [ "$1" = trial ]; then
  [ "$address" = localhost:8081 ]
  # Nothing that could reach the real Drive, addresses or backup.
  for path in $H/cloudflared $H/direct $H/backups /home/ubuntu/.config/rclone/rclone.conf /etc/cron.d/nextcloud-work-users-to-drive /var/lib/harrbor-restore/key; do [ ! -e "$path" ]; done
  must_not compgen -G '/etc/systemd/system/rclone-*'
  must_not crontab -u ubuntu -l
else
  [ "$address" = team.example ]
  docker ps -a --format '{{.Names}}' | grep -x harrbor-cloudflared
  docker ps --format '{{.Names}}' | grep -x harrbor-direct
  crontab -u ubuntu -l | grep nightly-backup
  must_not grep strata-test <<<"$(crontab -u ubuntu -l)"
  # The restored server makes its own backup again.
  sudo -u ubuntu $H/backups/nightly-backup.sh
fi
