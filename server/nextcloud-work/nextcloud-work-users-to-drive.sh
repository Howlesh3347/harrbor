#!/usr/bin/env bash
# Puts every Team Nextcloud user's files on Google Drive (Work-Nextcloud-Data/Users/<user>).
# New users are linked before they upload anything; an existing local folder is copied, checked, then linked.
set -uo pipefail
exec 9>/run/nc-users-to-drive.lock; flock -n 9 || exit 0
DATA=/opt/harrbor/nextcloud-work/html/data; DRIVE=/mnt/work/data/Users
KEEP=/opt/harrbor/nextcloud-work/pre-drive-originals; C=harrbor-nextcloud-work
log(){ echo "$(date -u +%FT%TZ) $*"; }
mountpoint -q /mnt/work/data && [ -d "$DRIVE" ] || exit 0
users="$(docker exec -u www-data $C php occ user:list --limit=1000 --output=json 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
print("\n".join(d) if d else "")')" || exit 0
while IFS= read -r u; do
  [[ "$u" =~ ^[A-Za-z0-9_@-][A-Za-z0-9_.@\ -]*$ ]] || { [ -n "$u" ] && log "skipped unusual user name"; continue; }
  [ -L "$DATA/$u" ] && continue
  if [ -e "$DATA/$u" ]; then
    # Leave it alone while someone is mid-upload.
    [ -n "$(find "$DATA/$u" -type f -mmin -5 -print -quit)" ] && continue
    sudo -u www-data mkdir -p "$DRIVE/$u"
    cp -rT --preserve=timestamps "$DATA/$u" "$DRIVE/$u" && diff -rq "$DATA/$u" "$DRIVE/$u" >/dev/null || { log "copy check failed; left local"; continue; }
    install -d -m 700 "$KEEP"; mv "$DATA/$u" "$KEEP/$u.$(date +%s)"
  else
    sudo -u www-data mkdir -p "$DRIVE/$u"
  fi
  ln -s "/var/www/work/data/Users/$u" "$DATA/$u"; chown -h www-data:www-data "$DATA/$u"
  log "linked a user to Google Drive"
done <<< "$users"
