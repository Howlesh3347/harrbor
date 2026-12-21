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
        "harrbor.db (SQLite)",
        "harrbor-mcp.db & .env",
        "nextcloud.sql (MariaDB)",
        "rclone.conf (Drive crypt keys)",
        "docker-compose & systemd configs",
        "service .env configs",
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

STAGE_DIR="$(mktemp -d /tmp/harrbor-backup.XXXXXX)"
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
if sudo docker ps --format '{{.Names}}' | grep -q '^harrbor-nextcloud-db$'; then
  sudo docker exec harrbor-nextcloud-db sh -c \
    'mariadb-dump -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' \
    > "$STAGE_DIR/nextcloud.sql"
fi

# 3. Encrypted snapshot to configured restic repository (data + keys + configs)
BACKUP_PATHS=("$STAGE_DIR")
for cfg in \
  /opt/harrbor/harrbor-api/.env \
  /opt/harrbor/harrbor-api/docker-compose.yml \
  /opt/harrbor/harrbor-mcp/.env \
  /opt/harrbor/nextcloud-work/.env \
  /opt/harrbor/nextcloud-work/docker-compose.yml \
  /opt/harrbor/cloudflared/docker-compose.yml \
  /opt/harrbor/backups/rclone-gdrive.service \
  /home/ubuntu/.config/rclone/rclone.conf; do
  if [[ -f "$cfg" ]]; then
    BACKUP_PATHS+=("$cfg")
  fi
done

restic "${SFTP_OPT[@]}" backup "${BACKUP_PATHS[@]}"
restic "${SFTP_OPT[@]}" forget \
  --keep-daily "$KEEP_DAILY" \
  --keep-weekly "$KEEP_WEEKLY" \
  --keep-monthly "$KEEP_MONTHLY" \
  --prune

SNAP_JSON="$(restic "${SFTP_OPT[@]}" snapshots --json)"
DURATION=$(( $(date +%s) - START_EPOCH ))
write_status "1" "ok" "" "$SNAP_JSON" "$REPO_MASKED" "$DURATION"

echo "[$(date -u +%FT%TZ)] Backup completed successfully (${DURATION}s)."
