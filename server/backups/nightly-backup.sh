#!/usr/bin/env bash
set -euo pipefail

# Provider-neutral encrypted backup script for Harrbor (restic).
# Supports any restic backend: SFTP/Storage Box, S3-compatible, Backblaze B2,
# local/NAS directory, or restic REST server.
#
# Usage:
#   ./nightly-backup.sh               # run backup + prune + update backup_status.json
#   ./nightly-backup.sh --status-only # query snapshots and refresh backup_status.json

STATUS_ONLY=0
if [[ "${1:-}" == "--status-only" ]]; then
  STATUS_ONLY=1
fi

ENV_FILE="/opt/harrbor/backups/.env"
DATA_DIR="/opt/harrbor/harrbor-api/data"
STATUS_FILE="${DATA_DIR}/backup_status.json"
POLICY_FILE="${DATA_DIR}/backup_policy.json"
mkdir -p "$DATA_DIR"

START_EPOCH="$(date +%s)"
RUN_AT="$(date -u +%FT%TZ)"

# Read optional UI policy overrides (target name, provider type, schedule, retention).
read_policy() {
  python3 - "$POLICY_FILE" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
defaults = {
    "target_name": "Hetzner Storage Box",
    "provider_type": "sftp",
    "schedule": "Daily 03:00 UTC",
    "keep_daily": 7,
    "keep_weekly": 4,
    "keep_monthly": 6,
}
if p.exists():
    try:
        loaded = json.loads(p.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            defaults.update({k: v for k, v in loaded.items() if k in defaults and v is not None})
    except Exception:
        pass
print(json.dumps(defaults))
PY
}

POLICY_JSON="$(read_policy)"
TARGET_NAME="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["target_name"])' "$POLICY_JSON")"
PROVIDER_TYPE="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["provider_type"])' "$POLICY_JSON")"
SCHEDULE_LABEL="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["schedule"])' "$POLICY_JSON")"
KEEP_DAILY="$(python3 -c 'import json,sys; print(int(json.loads(sys.argv[1])["keep_daily"]))' "$POLICY_JSON")"
KEEP_WEEKLY="$(python3 -c 'import json,sys; print(int(json.loads(sys.argv[1])["keep_weekly"]))' "$POLICY_JSON")"
KEEP_MONTHLY="$(python3 -c 'import json,sys; print(int(json.loads(sys.argv[1])["keep_monthly"]))' "$POLICY_JSON")"

write_status() {
  local configured="$1"
  local last_status="$2"
  local last_error="$3"
  local snapshots_json="$4"
  local repo_masked="$5"
  local duration="$6"
  local tmp_file="${STATUS_FILE}.tmp"

  python3 - "$tmp_file" "$configured" "$TARGET_NAME" "$PROVIDER_TYPE" "$repo_masked" \
    "$SCHEDULE_LABEL" "$KEEP_DAILY" "$KEEP_WEEKLY" "$KEEP_MONTHLY" \
    "$RUN_AT" "$last_status" "$last_error" "$duration" "$snapshots_json" "$STATUS_FILE" <<'PY'
import json, sys
from pathlib import Path

(
    tmp_path, configured, target_name, provider_type, repo_masked,
    schedule, keep_daily, keep_weekly, keep_monthly,
    run_at, last_status, last_error, duration, snapshots_raw, status_path
) = sys.argv[1:16]

prev = {}
sp = Path(status_path)
if sp.exists():
    try:
        prev = json.loads(sp.read_text(encoding="utf-8"))
    except Exception:
        prev = {}

try:
    snaps_all = json.loads(snapshots_raw) if snapshots_raw.strip() else []
except Exception:
    snaps_all = prev.get("snapshots", [])

trimmed = []
if isinstance(snaps_all, list):
    for s in sorted(snaps_all, key=lambda x: str(x.get("time", "")), reverse=True)[:10]:
        if not isinstance(s, dict):
            continue
        trimmed.append({
            "short_id": str(s.get("short_id") or str(s.get("id", ""))[:8]),
            "time": str(s.get("time", "")),
            "hostname": str(s.get("hostname", "")),
            "paths": [str(p) for p in (s.get("paths") or [])][:5],
        })

effective_run_at = run_at
if last_status == "preserve":
    last_status = prev.get("last_status", "ok" if trimmed else "never")
    effective_run_at = prev.get("last_run_at") or (trimmed[0]["time"] if trimmed else "")
    last_error = prev.get("last_error")
    duration = prev.get("last_duration_seconds", 0)
else:
    last_error = last_error or None
    duration = float(duration)

payload = {
    "configured": configured == "1",
    "target_name": target_name,
    "provider_type": provider_type,
    "repository_masked": repo_masked,
    "encryption": "restic AES-256",
    "schedule": schedule,
    "retention": {
        "daily": int(keep_daily),
        "weekly": int(keep_weekly),
        "monthly": int(keep_monthly),
    },
    "last_run_at": effective_run_at,
    "last_status": last_status,
    "last_error": last_error,
    "last_duration_seconds": duration,
    "included_items": [
        "Google Drive: personal Harrbor files, with Photos",
        "Google Drive: team files",
        "Strata uploads, templates & downloads",
        "Nextcloud database, settings & apps",
        "Harrbor API & MCP code, data & databases",
        "Server apps made here (Wealthfolio)",
        "Drive encryption keys, service & schedule configs",
    ],
    "snapshots": trimmed,
}
Path(tmp_path).write_text(json.dumps(payload, indent=2), encoding="utf-8")
PY
  chmod 644 "$tmp_file"
  mv "$tmp_file" "$STATUS_FILE"
}

if [[ ! -f "$ENV_FILE" ]]; then
  echo "[$RUN_AT] Skipping backup: $ENV_FILE not configured yet."
  write_status "0" "never" "Backup target not configured on server." "[]" "" "0"
  exit 0
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

: "${RESTIC_REPOSITORY:?Set RESTIC_REPOSITORY in /opt/harrbor/backups/.env}"
: "${RESTIC_PASSWORD:?Set RESTIC_PASSWORD in /opt/harrbor/backups/.env}"

# Produce a credential-free display label for the repository.
REPO_MASKED="$(python3 - "$RESTIC_REPOSITORY" <<'PY'
import re, sys
raw = sys.argv[1].strip()
# Strip any embedded user:pass@ credentials safely
cleaned = re.sub(r'([a-zA-Z0-9+.-]+://)([^/@]+@)', r'\1', raw)
# Also handle sftp:user@host:...
cleaned = re.sub(r'^(sftp:)([^/@]+@)', r'\1', cleaned)
print(cleaned[:120])
PY
)"

SSH_KEY="${BACKUP_SSH_KEY:-${HETZNER_SSH_KEY:-/home/ubuntu/.ssh/hetzner_backup_ed25519}}"
SFTP_OPT=()
if [[ "$RESTIC_REPOSITORY" == sftp:* && -f "$SSH_KEY" ]]; then
  SFTP_OPT=(-o "sftp.args=-i ${SSH_KEY} -o StrictHostKeyChecking=accept-new")
fi

# Status-only refresh mode: query snapshots without creating a new backup.
if [[ "$STATUS_ONLY" -eq 1 ]]; then
  if SNAP_JSON="$(restic "${SFTP_OPT[@]}" snapshots --json 2>/tmp/harrbor-backup-err.$$)"; then
    rm -f "/tmp/harrbor-backup-err.$$"
    write_status "1" "preserve" "" "$SNAP_JSON" "$REPO_MASKED" "0"
    echo "[$RUN_AT] Refreshed backup_status.json."
    exit 0
  else
    ERR_MSG="$(head -c 300 "/tmp/harrbor-backup-err.$$" 2>/dev/null || echo 'Failed to query snapshots')"
    rm -f "/tmp/harrbor-backup-err.$$"
    write_status "1" "error" "$ERR_MSG" "[]" "$REPO_MASKED" "0"
    echo "[$RUN_AT] Status refresh failed: $ERR_MSG"
    exit 1
  fi
fi

# Only one real backup at a time (cron and the manual trigger both land here).
exec 9>/tmp/harrbor-backup-run.lock
if ! flock -n 9; then
  echo "[$RUN_AT] Another backup is already running; skipped."
  exit 0
fi

# Never record an empty Drive as a good backup: every mount must be up.
for m in /mnt/backup-ro/personal /mnt/work/data; do
  if ! mountpoint -q "$m" || ! timeout 60 sudo ls "$m" >/dev/null; then
    write_status "1" "error" "Google Drive link $m is down; backup not run." "" "$REPO_MASKED" "0"
    echo "[$RUN_AT] ERROR: $m is not mounted."
    exit 1
  fi
done

# A fixed path lets restic compare each night with the last one.
STAGE_DIR="/var/tmp/harrbor-backup-stage"
rm -rf "$STAGE_DIR"
install -d -m 700 "$STAGE_DIR"
cleanup() {
  rm -rf "$STAGE_DIR"
}
on_err() {
  local rc=$?
  local dur=$(( $(date +%s) - START_EPOCH ))
  write_status "1" "error" "Backup command failed (exit $rc). Check /var/log/harrbor-backup.log." "" "$REPO_MASKED" "$dur" || true
  exit "$rc"
}
trap cleanup EXIT
trap on_err ERR

# 1. Atomic SQLite backup of harrbor-api database
if [[ -f "${DATA_DIR}/harrbor.db" ]]; then
  python3 - <<'PY' "${DATA_DIR}/harrbor.db" "$STAGE_DIR/harrbor.db"
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
dst.close()
src.close()
PY
fi

# 1b. Atomic SQLite backup of harrbor-mcp database
MCP_DB_FILE="/opt/harrbor/harrbor-mcp/data/mcp.db"
if [[ -f "$MCP_DB_FILE" ]]; then
  python3 - <<'PY' "$MCP_DB_FILE" "$STAGE_DIR/harrbor-mcp.db"
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
dst.close()
src.close()
PY
fi

# 2. Consistent MariaDB dump for Team Nextcloud
if grep -q '^harrbor-nextcloud-db$' <<< "$(sudo docker ps --format '{{.Names}}')"; then
  sudo docker exec harrbor-nextcloud-db sh -c \
    'mariadb-dump --single-transaction --quick -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' \
    > "$STAGE_DIR/nextcloud.sql"
fi

# 2b. Consistent dump of Runtipi's database (which apps are installed, and how)
if grep -q '^runtipi-db$' <<< "$(sudo docker ps --format '{{.Names}}')"; then
  sudo docker exec runtipi-db pg_dump -U tipi tipi > "$STAGE_DIR/runtipi.sql"
fi

# 2c. Atomic copies of the server apps' own SQLite databases (Wealthfolio), and
#     of Photos: its library and the queue of its worker
sudo python3 - <<'PY' "$STAGE_DIR" /opt/harrbor/runtipi/app-data \
  "$DATA_DIR/library/photos.db" /opt/harrbor/harrbor-api/worker/jobs.db
import pathlib, sqlite3, sys
stage, root = map(pathlib.Path, sys.argv[1:3])
copies = {path: f"wealthfolio-{path.parent.name}.db" for path in sorted(root.glob("harrbor/wealthfolio/data/profiles/*/app.db"))}
copies |= {path: f"photos-{path.name}" for path in map(pathlib.Path, sys.argv[3:]) if path.is_file()}
for path, name in copies.items():
    target = stage / name
    src = sqlite3.connect(f"file:{path}?mode=ro", uri=True, timeout=30)
    dst = sqlite3.connect(target)
    src.backup(dst)
    dst.close()
    src.close()
PY

# 2d. Server apps that are made on this server and can be downloaded nowhere.
install -d "$STAGE_DIR/images"
for image in $(sudo docker ps --format '{{.Image}}' | grep '^harrbor/' | sort -u || true); do
  name="${image#harrbor/}"
  sudo docker save "$image" > "$STAGE_DIR/images/${name/:/-}.tar"
done

crontab -l > "$STAGE_DIR/crontab-ubuntu.txt" 2>/dev/null || true

# 3. Encrypted snapshot: databases, Google Drive, Nextcloud, server code + configs.
#    (The Harrbor Windows/Android apps live on GitHub and are not included.)
BACKUP_PATHS=("$STAGE_DIR")
for item in \
  /mnt/backup-ro/personal \
  /mnt/work/data \
  /opt/harrbor/nextcloud-work/.env \
  /opt/harrbor/nextcloud-work/docker-compose.yml \
  /opt/harrbor/nextcloud-work/zz-nc-stability.ini \
  /opt/harrbor/nextcloud-work/onlyoffice \
  /opt/harrbor/nextcloud-work/html/config \
  /opt/harrbor/nextcloud-work/html/custom_apps \
  /opt/harrbor/nextcloud-work/html/data \
  /opt/harrbor/harrbor-api \
  /opt/harrbor/harrbor-mcp \
  /opt/harrbor/cloudflared \
  /opt/harrbor/direct \
  /opt/harrbor/backups \
  /home/ubuntu/.config/rclone/rclone.conf \
  /etc/fuse.conf \
  /etc/systemd/system/rclone-gdrive.service \
  /etc/systemd/system/rclone-work-data.service \
  /etc/systemd/system/rclone-backup-personal.service \
  /etc/systemd/system/rclone-photos.service \
  /opt/harrbor/bin \
  /opt/harrbor/runtipi \
  /etc/systemd/system/harrbor-mcp.service \
  /etc/systemd/system/harrbor-mcp-ctl.service \
  /etc/cron.d/nextcloud-work-watchdog \
  /etc/cron.d/nextcloud-work-users-to-drive \
  /usr/local/bin/nextcloud-work-watchdog.sh \
  /usr/local/bin/nextcloud-work-users-to-drive.sh; do
  if sudo test -e "$item"; then
    BACKUP_PATHS+=("$item")
  fi
done

# Root is needed to read Nextcloud's files. Drive has no stable inode/ctime.
RESTIC=(sudo --preserve-env=RESTIC_REPOSITORY,RESTIC_PASSWORD restic "${SFTP_OPT[@]}")
NOTE=""
RC=0
"${RESTIC[@]}" backup --tag full --group-by host,tags --ignore-inode --ignore-ctime \
  --exclude='/opt/harrbor/nextcloud-work/html/data/appdata_*/preview' \
  --exclude='/opt/harrbor/nextcloud-work/html/data/nextcloud.log*' \
  --exclude='/opt/harrbor/harrbor-mcp/.venv' \
  --exclude='/opt/harrbor/runtipi/repos' --exclude='/opt/harrbor/runtipi/logs' \
  --exclude='/opt/harrbor/runtipi/data/postgres' --exclude='/opt/harrbor/runtipi/backups' \
  --exclude='/opt/harrbor/harrbor-api/data/library/previews' \
  --exclude='__pycache__' --exclude='.pytest_cache' \
  "${BACKUP_PATHS[@]}" || RC=$?
if [[ "$RC" -eq 3 ]]; then
  NOTE="Backup saved, but some files could not be read. Check /var/log/harrbor-backup.log."
elif [[ "$RC" -ne 0 ]]; then
  (exit "$RC")
fi
"${RESTIC[@]}" forget --tag full --group-by host,tags \
  --keep-daily "$KEEP_DAILY" \
  --keep-weekly "$KEEP_WEEKLY" \
  --keep-monthly "$KEEP_MONTHLY" \
  --prune

SNAP_JSON="$(restic "${SFTP_OPT[@]}" snapshots --json)"
DURATION=$(( $(date +%s) - START_EPOCH ))
write_status "1" "ok" "$NOTE" "$SNAP_JSON" "$REPO_MASKED" "$DURATION"

echo "[$(date -u +%FT%TZ)] Backup completed successfully (${DURATION}s)."
