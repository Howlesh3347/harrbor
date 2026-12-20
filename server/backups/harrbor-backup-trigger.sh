#!/usr/bin/env bash
set -euo pipefail

# Host-side cron helper: checks for a manual backup trigger written by harrbor-api
# and runs nightly-backup.sh safely with flock to avoid overlapping runs.

TRIGGER_FILE="/opt/harrbor/harrbor-api/data/backup_trigger.json"
LOCK_FILE="/tmp/harrbor-backup.lock"

if [[ ! -f "$TRIGGER_FILE" ]]; then
  exit 0
fi

rm -f "$TRIGGER_FILE"
exec flock -n "$LOCK_FILE" /opt/harrbor/backups/nightly-backup.sh >> /var/log/harrbor-backup.log 2>&1
