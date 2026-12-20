#!/usr/bin/env bash
set -euo pipefail

# Nightly encrypted backup of Harrbor SQLite DB + Nextcloud DB to Hetzner Storage Box.
ENV_FILE="/opt/harrbor/backups/.env"
if [[ ! -f "$ENV_FILE" ]]; then
  echo "[$(date -u +%FT%TZ)] Skipping backup: $ENV_FILE not configured yet."
  exit 0
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

: "${RESTIC_REPOSITORY:?Set RESTIC_REPOSITORY in /opt/harrbor/backups/.env}"
: "${RESTIC_PASSWORD:?Set RESTIC_PASSWORD in /opt/harrbor/backups/.env}"

SSH_KEY="${HETZNER_SSH_KEY:-/home/ubuntu/.ssh/hetzner_backup_ed25519}"
SFTP_OPT=()
if [[ -f "$SSH_KEY" ]]; then
  SFTP_OPT=(-o "sftp.command=ssh -p 23 -i ${SSH_KEY} -o StrictHostKeyChecking=accept-new -s %s sftp")
fi

STAGE_DIR="$(mktemp -d /tmp/harrbor-backup.XXXXXX)"
trap 'rm -rf "$STAGE_DIR"' EXIT

# 1. Atomic SQLite backup of harrbor-api database
if [[ -f /opt/harrbor/harrbor-api/data/harrbor.db ]]; then
  python3 - <<'PY' "$STAGE_DIR/harrbor.db"
import sqlite3, sys
src = sqlite3.connect("/opt/harrbor/harrbor-api/data/harrbor.db")
dst = sqlite3.connect(sys.argv[1])
src.backup(dst)
dst.close()
src.close()
PY
fi

# 2. Consistent MariaDB dump for Team Nextcloud
if sudo docker ps --format '{{.Names}}' | grep -q '^harrbor-nextcloud-db$'; then
  sudo docker exec harrbor-nextcloud-db sh -c \
    'mariadb-dump -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' \
    > "$STAGE_DIR/nextcloud.sql"
fi

# 3. Encrypted snapshot to Hetzner Storage Box
restic "${SFTP_OPT[@]}" backup "$STAGE_DIR" /opt/harrbor/harrbor-api/.env /opt/harrbor/nextcloud-work/.env
restic "${SFTP_OPT[@]}" forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune

echo "[$(date -u +%FT%TZ)] Nightly backup completed successfully."
