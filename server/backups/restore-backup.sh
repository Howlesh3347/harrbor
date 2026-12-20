#!/usr/bin/env bash
set -euo pipefail

# Non-destructive restore and integrity verifier for Harrbor restic backups.
# Usage:
#   ./restore-backup.sh latest
#   ./restore-backup.sh <snapshot_id> [--target /tmp/my-restore]

SNAPSHOT_ID="${1:-latest}"
shift || true

TARGET_DIR="/tmp/harrbor-restore-${SNAPSHOT_ID}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET_DIR="${2:?Missing directory after --target}"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

ENV_FILE="/opt/harrbor/backups/.env"
if [[ ! -f "$ENV_FILE" ]]; then
  echo "Error: $ENV_FILE not found." >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

: "${RESTIC_REPOSITORY:?Set RESTIC_REPOSITORY in /opt/harrbor/backups/.env}"
: "${RESTIC_PASSWORD:?Set RESTIC_PASSWORD in /opt/harrbor/backups/.env}"

SSH_KEY="${BACKUP_SSH_KEY:-${HETZNER_SSH_KEY:-/home/ubuntu/.ssh/hetzner_backup_ed25519}}"
SFTP_OPT=()
if [[ "$RESTIC_REPOSITORY" == sftp:* && -f "$SSH_KEY" ]]; then
  SFTP_OPT=(-o "sftp.args=-i ${SSH_KEY} -o StrictHostKeyChecking=accept-new")
fi

mkdir -p "$TARGET_DIR"
echo "Restoring snapshot '${SNAPSHOT_ID}' into '${TARGET_DIR}'..."
restic "${SFTP_OPT[@]}" restore "$SNAPSHOT_ID" --target "$TARGET_DIR"

echo ""
echo "=== Integrity checks ==="
DB_FOUND="$(find "$TARGET_DIR" -name 'harrbor.db' -type f | head -n 1 || true)"
if [[ -n "$DB_FOUND" ]]; then
  RESULT="$(python3 - "$DB_FOUND" <<'PY'
import sqlite3, sys
conn = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
row = conn.execute("PRAGMA integrity_check;").fetchone()
conn.close()
print(row[0] if row else "unknown")
PY
)"
  echo "harrbor.db: $RESULT ($DB_FOUND)"
  if [[ "$RESULT" != "ok" ]]; then
    echo "Error: SQLite integrity check failed!" >&2
    exit 1
  fi
else
  echo "harrbor.db: not found in snapshot"
fi

SQL_FOUND="$(find "$TARGET_DIR" -name 'nextcloud.sql' -type f | head -n 1 || true)"
if [[ -n "$SQL_FOUND" ]]; then
  SIZE_BYTES="$(wc -c < "$SQL_FOUND" | tr -d ' ')"
  echo "nextcloud.sql: ${SIZE_BYTES} bytes ($SQL_FOUND)"
  if [[ "$SIZE_BYTES" -le 0 ]]; then
    echo "Error: nextcloud.sql is empty!" >&2
    exit 1
  fi
else
  echo "nextcloud.sql: not found in snapshot"
fi

echo ""
echo "Restore complete (non-destructive). Live databases were NOT modified."
echo "Review files under: $TARGET_DIR"
