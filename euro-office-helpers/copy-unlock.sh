#!/bin/bash
# Copy-unlock: lets people COPY text in the document editor even when downloads are blocked
# (a share without download, or "disable download" in the ONLYOFFICE settings).
# Download and print stay blocked. It edits one line in the Nextcloud ONLYOFFICE connector app
# (or the Euro-Office connector on Nextcloud All-in-One). An update of that app undoes it,
# so re-run this script after updates, or turn on autorepair.
#
# Run ON THE SERVER (after: ssh root@<server-ip>):
#   bash copy-unlock.sh                    turn copying on (safe to repeat)
#   bash copy-unlock.sh status             show whether copying is on
#   bash copy-unlock.sh undo               put the original line back
#   bash copy-unlock.sh autorepair on|off  every 10 min: re-apply if an app update undid it
#
# Override (only if auto-detection fails):  NC=<nextcloud container name>

set -euo pipefail
SELF="$(readlink -f "$0")"
MODE="${1:-apply}"
CRON_FILE="/etc/cron.d/copy-unlock-watch"
LOG="/var/log/copy-unlock-watch.log"
OFF='["copy"] = false;'
ON='["copy"] = true;'

die() { echo "ERROR: $*" >&2; exit 1; }
# kit 2.15: background jobs go to the kit's one timer (lib/jobs.py) when it is around; otherwise their own cron file
kit_job() {   # kit_job NAME MINUTES COMMAND NOTE OLD_CRON_FILE
  local j
  for j in "$(cd "$(dirname "$SELF")" 2>/dev/null && pwd)/../lib/jobs.py" /opt/server-kit/lib/jobs.py /etc/server-kit/jobs.py; do
    [ -f "$j" ] && python3 "$j" add "$1" "$2" "$3" --note "$4" --old-cron "$5" && return 0
  done
  return 1
}
kit_job_off() { local j; for j in /etc/server-kit/jobs.py /opt/server-kit/lib/jobs.py; do [ -f "$j" ] && { python3 "$j" remove "$1"; return 0; }; done; return 0; }

if [ "$MODE" = autorepair ]; then
  case "${2:-}" in
    on)  if ! kit_job copy-unlock-repair 10 "/bin/bash $SELF repair >> $LOG 2>&1" "document editor: Copy stays allowed after updates" "$CRON_FILE"; then
           printf '%s\n%s\n' 'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin' \
             "*/10 * * * * root /bin/bash $SELF repair >> $LOG 2>&1" > "$CRON_FILE"
           chmod 644 "$CRON_FILE"
         fi
         echo "Copy-unlock auto-repair ON (checks every 10 minutes). Keep this script at $SELF." ;;
    off) rm -f "$CRON_FILE"; kit_job_off copy-unlock-repair; echo "Copy-unlock auto-repair OFF." ;;
    *)   die "usage: bash $SELF autorepair on|off" ;;
  esac
  exit 0
fi

command -v docker >/dev/null || die "docker not found. Run this on the server (after ssh root@...)."

# find the Nextcloud container and the connector file inside it
FILE=""
candidates="${NC:-$(docker ps --format '{{.Names}}' | grep -i nextcloud || true)}"
for c in $candidates; do
  for app in onlyoffice eurooffice; do
    f="/var/www/html/custom_apps/$app/lib/Controller/EditorApiController.php"
    if docker exec "$c" test -f "$f" 2>/dev/null; then NC="$c"; FILE="$f"; break 2; fi
  done
done
if [ -z "$FILE" ]; then
  [ "$MODE" = repair ] && exit 0
  die "could not find the ONLYOFFICE connector inside a Nextcloud container. Is the ONLYOFFICE app installed in Nextcloud? (docker ps shows the names; override with NC=<name>)"
fi

count() { docker exec "$NC" grep -cF "$1" "$FILE" || true; }
# the untouched original is kept outside the app's folder (in Nextcloud's config folder): inside it, Nextcloud's
# integrity check reported it as an extra file. One "changed file" warning remains: that is the copy unlock itself.
BAK="/var/www/html/config/copy-unlock.$(basename "$(dirname "$(dirname "$(dirname "$FILE")")")").EditorApiController.php.orig"
if docker exec "$NC" test -e "$FILE.bak-original" 2>/dev/null; then
  docker exec "$NC" sh -c "test -e '$BAK' || cp -p '$FILE.bak-original' '$BAK'; rm -f '$FILE.bak-original'"
fi

case "$MODE" in
  apply|repair)
    n_off=$(count "$OFF")
    if [ "$n_off" = 0 ]; then
      [ "$MODE" = apply ] && echo "Copying is already ON (nothing to change)."
      exit 0
    fi
    [ "$MODE" = repair ] && echo "$(date '+%F %T') copy lock is back (probably an app update); re-applying"
    docker exec "$NC" test -e "$BAK" || docker exec "$NC" cp -p "$FILE" "$BAK"
    docker exec "$NC" sed -i 's/\["copy"\] = false;/["copy"] = true;/g' "$FILE"
    [ "$(count "$OFF")" = 0 ] && [ "$(count "$ON")" != 0 ] || die "the change did not apply. Nothing else was touched."
    echo "SUCCESS. Copying is ON in $NC ($FILE). Downloads and printing stay blocked."
    echo "Reload the document in your browser (Ctrl+F5)."
    ;;
  status)
    echo "Container: $NC"
    echo "File     : $FILE"
    docker exec "$NC" grep -nF '["copy"]' "$FILE" || true
    if [ "$(count "$OFF")" = 0 ]; then echo "RESULT   : copying is ON"; else echo "RESULT   : copying is still BLOCKED (run: bash $SELF)"; fi
    ;;
  undo)
    docker exec "$NC" sed -i 's/\["copy"\] = true;/["copy"] = false;/g' "$FILE"
    echo "Done. The original copy lock is back."
    ;;
  *) die "unknown command '$MODE'. Use: (nothing) | status | undo | autorepair on|off" ;;
esac
