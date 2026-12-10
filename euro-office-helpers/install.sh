#!/bin/bash
# Euro-Office helpers: installer for the plugins in ./plugins (Docker, built for Nextcloud All-in-One;
# container, settings file and plugin folder are detected automatically).
#
#   auto-sync-cc      content controls with the same tag stay identical
#   fit-images-menu   right-click > Auto Resize Selected Cell Images / Auto Resize Cell Images Toggle
#
# Run ON THE SERVER (after: ssh root@<server-ip>):
#   bash install.sh                        install or reinstall every plugin in ./plugins (safe to repeat)
#   bash install.sh install <plugin>       only that plugin
#   bash install.sh status                 what is installed right now
#   bash install.sh uninstall [<plugin>]   remove all (or only that plugin)
#   bash install.sh autorepair on|off      every 10 min: if an update wiped a plugin, reinstall it
#
# Overrides (only if auto-detection picks wrong or finds several):
#   CONTAINER=<docker container name>   BASE=<folder that holds the plugin folders, default ./plugins next to this script>
#
# Install restarts ONLY the Euro-Office container (about a minute).

set -euo pipefail

SELF="$(readlink -f "$0")"
BASE="${BASE:-$(dirname "$SELF")/plugins}"
MODE="${1:-install}"
ONLY="${2:-}"
declare -A GUIDS=(
  [auto-sync-cc]='asc.{8A3F2C10-5B7E-4D21-9C64-1E0F7A2B9D35}'
  [auto-fit-images]='asc.{B7D4E2A1-3C58-4F96-8A0D-6E1F9C2B4A73}'
  [fit-images-menu]='asc.{2C5C893A-6AF0-4455-A59F-7F8F8995ACFC}'
)
ALL_NAMES=(auto-sync-cc fit-images-menu)
LEGACY_NAMES=(auto-fit-images)   # an old fixed-size plugin from earlier testing: can only be uninstalled
PLUGINS_JS_URL="https://onlyoffice.github.io/sdkjs-plugins/v1/plugins.js"
LOCK="${LOCK:-/var/lock/auto-sync.lock}"
CRON_DIR="${CRON_DIR:-/etc/cron.d}"
LOG="${LOG:-/var/log/auto-sync-watch.log}"

say() { echo "$*"; }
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

command -v docker  >/dev/null || die "docker not found. Run this on the server that hosts Nextcloud (after ssh root@...)."
command -v python3 >/dev/null || die "python3 not found on the server."

C=""; CONF=""; PLUGDIR=""
dx() { docker exec "$C" "$@"; }

# which plugins this run is about
valid_name() { local n; for n in "${ALL_NAMES[@]}" "${LEGACY_NAMES[@]}"; do [ "$n" = "$1" ] && return 0; done; return 1; }
if [ -n "$ONLY" ] && [ "$MODE" != "autorepair" ]; then
  valid_name "$ONLY" || die "unknown plugin '$ONLY'. Known: ${ALL_NAMES[*]}"
  if [ "$MODE" = install ]; then local_ok=0; for n in "${ALL_NAMES[@]}"; do [ "$n" = "$ONLY" ] && local_ok=1; done; [ "$local_ok" = 1 ] || die "'$ONLY' cannot be installed (old plugin). Known: ${ALL_NAMES[*]}"; fi
fi
wanted() { if [ -n "$ONLY" ]; then echo "$ONLY"; elif [ "$MODE" = uninstall ]; then printf '%s\n' "${ALL_NAMES[@]}" "${LEGACY_NAMES[@]}"; else printf '%s\n' "${ALL_NAMES[@]}"; fi; }
has_files() { [ -f "$BASE/$1/config.json" ] && [ -f "$BASE/$1/index.html" ] && [ -f "$BASE/$1/code.js" ]; }

# ---------------------------------------------------------------- detection
find_container() {
  if [ -n "${CONTAINER:-}" ]; then C="$CONTAINER"; return 0; fi
  local list n
  # 1st choice: a container whose IMAGE is a document server (Umbrel runs onlyoffice/documentserver
  # next to helper containers that also have "onlyoffice" in their names, e.g. *_web_1, *_app_proxy_1)
  list=$(docker ps --format '{{.Names}} {{.Image}}' | awk 'tolower($2) ~ /documentserver|euro-?office/ {print $1}' || true)
  n=$(printf '%s\n' "$list" | grep -c . || true)
  if [ "$n" -eq 0 ]; then
    list=$(docker ps --format '{{.Names}} {{.Image}}' | awk 'tolower($0) ~ /euro-?office|onlyoffice|documentserver/ && tolower($0) !~ /app_proxy|_web_/ {print $1}' || true)
    n=$(printf '%s\n' "$list" | grep -c . || true)
  fi
  if [ "$n" -eq 0 ]; then return 1; fi
  if [ "$n" -gt 1 ]; then
    die "several possible containers found: $(echo $list). Re-run as:  CONTAINER=<name> bash $SELF $MODE"
  fi
  C="$list"
}

locate() {
  CONF=$(dx find /etc -maxdepth 4 -name local.json -path '*/documentserver/local.json' -not -type l 2>/dev/null | head -1 || true)
  [ -n "$CONF" ] || die "could not find the document server's local.json inside $C (looked under /etc). Nothing was changed."
  local brand
  brand=$(echo "$CONF" | cut -d/ -f3)            # /etc/<brand>/documentserver/local.json
  PLUGDIR="/var/www/$brand/documentserver/sdkjs-plugins"
  if ! dx test -d "$PLUGDIR"; then
    PLUGDIR=$(dx find /var/www /usr/share /opt -maxdepth 5 -type d -name sdkjs-plugins 2>/dev/null | head -1 || true)
  fi
  [ -n "$PLUGDIR" ] || die "could not find the sdkjs-plugins folder inside $C. Nothing was changed."
}

plugin_installed() {   # $1 = name
  dx test -f "$PLUGDIR/$1/config.json" && dx test -f "$PLUGDIR/$1/plugins.js" && dx grep -qF "${GUIDS[$1]}" "$CONF"
}

all_present_installed() {   # every plugin whose folder exists in $BASE
  local n
  for n in "${ALL_NAMES[@]}"; do
    if has_files "$n" && ! plugin_installed "$n"; then return 1; fi
  done
  return 0
}

container_state() {
  docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$C" 2>/dev/null || true
}

wait_ready() {
  say "Waiting for the container to come back (up to ~3 minutes)..."
  sleep 5
  local i s
  for i in $(seq 1 36); do
    s=$(container_state)
    if [ "$s" = "healthy" ]; then return 0; fi
    if [ "$s" = "running" ]; then sleep 20; return 0; fi
    sleep 5
  done
  say "WARNING: container is not healthy yet. Check with: docker ps"
  return 1
}

# ---------------------------------------------------------------- plugins.js
valid_pluginsjs() { [ -s "$1" ] && [ "$(wc -c < "$1")" -gt 1000 ] && grep -q 'Asc' "$1"; }

ensure_plugins_js() {   # $@ = plugin names being installed; every folder gets the same plugins.js
  local first="$1" f found n
  f="$BASE/$first/plugins.js"
  if ! valid_pluginsjs "$f"; then
    for n in "${ALL_NAMES[@]}"; do   # a copy saved by an earlier install in any plugin folder
      if valid_pluginsjs "$BASE/$n/plugins.js"; then cp "$BASE/$n/plugins.js" "$f"; break; fi
    done
  fi
  if ! valid_pluginsjs "$f"; then
    say "plugins.js not saved yet; looking for one inside the container..."
    found=$(dx find "$PLUGDIR" -maxdepth 3 -name plugins.js -not -path '*/auto-*/*' -not -path '*/fit-images-*/*' 2>/dev/null | head -1 || true)
    if [ -n "$found" ]; then docker cp "$C:$found" "$f" >/dev/null 2>&1 || true; fi
  fi
  if ! valid_pluginsjs "$f" && command -v curl >/dev/null; then
    say "Not found there; downloading from $PLUGINS_JS_URL ..."
    curl -fsSL --max-time 30 -o "$f" "$PLUGINS_JS_URL" 2>/dev/null || true
  fi
  if valid_pluginsjs "$f"; then
    for n in "$@"; do [ "$n" = "$first" ] || cp "$f" "$BASE/$n/plugins.js"; done
    say "plugins.js ready (a copy is kept in $BASE/$first/ for future reinstalls)."
  else
    rm -f "$f"
    die "could not get plugins.js. On your laptop download $PLUGINS_JS_URL (open it in a browser, Save as plugins.js) and send it:  scp plugins.js root@<server-ip>:$BASE/$first/   then run this script again."
  fi
}

# ---------------------------------------------------------------- settings edit
edit_autostart() {   # $1 = add | remove ; rest = plugin GUIDs
  local action="$1" tmp own mode
  shift
  tmp=$(mktemp)
  docker cp "$C:$CONF" "$tmp" >/dev/null
  python3 -I - "$tmp" "$action" "$@" <<'PYEOF'
import json, sys
p, action, guids = sys.argv[1], sys.argv[2], sys.argv[3:]
j = json.load(open(p))
pl = j.setdefault('services', {}).setdefault('CoAuthoring', {}).setdefault('plugins', {})
lst = pl.setdefault('autostart', [])
for guid in guids:
    if action == 'add' and guid not in lst:
        lst.append(guid)
    if action == 'remove' and guid in lst:
        lst.remove(guid)
json.dump(j, open(p, 'w'), indent=2)
PYEOF
  python3 -I -c "import json,sys; json.load(open(sys.argv[1]))" "$tmp" || { rm -f "$tmp"; die "edited settings were not valid JSON; nothing changed."; }
  # one untouched copy of the ORIGINAL settings, made only the first time
  if ! dx test -e "$CONF.bak-original"; then dx cp -p "$CONF" "$CONF.bak-original"; fi
  own=$(dx stat -c '%u:%g' "$CONF"); mode=$(dx stat -c '%a' "$CONF")
  chmod 644 "$tmp"
  docker cp "$tmp" "$C:$CONF" >/dev/null
  dx chown "$own" "$CONF" || true
  dx chmod "$mode" "$CONF" || true
  rm -f "$tmp"
}

# ---------------------------------------------------------------- actions
do_install() {
  local names=() n guids=() i=0 total
  for n in $(wanted); do
    if has_files "$n"; then names+=("$n"); else say "Skipping $n: no complete folder at $BASE/$n"; fi
  done
  [ "${#names[@]}" -gt 0 ] || die "no plugin folders found in $BASE (need config.json, index.html, code.js in each). Is the whole euro-office-helpers folder on the server? See GUIDE.md, 'Install'."
  ensure_plugins_js "${names[@]}"
  total=$(( ${#names[@]} + 2 ))
  for n in "${names[@]}"; do
    i=$((i+1)); say "$i/$total Copying $n into $C ..."
    dx rm -rf "$PLUGDIR/$n"
    docker cp "$BASE/$n" "$C:$PLUGDIR/$n" >/dev/null
    dx chmod -R a+rX "$PLUGDIR/$n" || true
    guids+=("${GUIDS[$n]}")
  done
  i=$((i+1)); say "$i/$total Registering to start automatically, then restarting Euro-Office (about a minute) ..."
  edit_autostart add "${guids[@]}"
  docker restart "$C" >/dev/null
  wait_ready || true
  i=$((i+1)); say "$i/$total Checking ..."
  local bad=0
  for n in "${names[@]}"; do
    if plugin_installed "$n"; then say "  OK: $n"; else say "  FAILED: $n"; bad=1; fi
  done
  if [ "$bad" -eq 0 ]; then
    say "SUCCESS. In your browser press Ctrl+F5, then open a document."
  else
    die "install finished but a check failed. Run:  bash $SELF status"
  fi
}

do_uninstall() {
  local n guids=()
  say "1/3 Removing plugin files ..."
  for n in $(wanted); do dx rm -rf "$PLUGDIR/$n"; guids+=("${GUIDS[$n]}"); done
  say "2/3 Removing the autostart entries ..."
  edit_autostart remove "${guids[@]}"
  say "3/3 Restarting Euro-Office ..."
  docker restart "$C" >/dev/null
  wait_ready || true
  say "Done. Removed. (Original settings backup, if you ever need it: $CONF.bak-original inside $C)"
}

do_status() {
  local n bad=0 shown=0
  say "Container : $C   (state: $(container_state))"
  say "Settings  : $CONF"
  say "Plugins   : $PLUGDIR"
  for n in "${ALL_NAMES[@]}"; do
    local f="missing" a="not registered"
    dx test -f "$PLUGDIR/$n/config.json" && f="present"
    dx grep -qF "${GUIDS[$n]}" "$CONF" && a="registered"
    if plugin_installed "$n"; then say "  $n : INSTALLED"; shown=1
    else
      if has_files "$n"; then say "  $n : NOT INSTALLED (files $f, autostart $a)"; bad=1
      else say "  $n : not set up (no folder $BASE/$n)"; fi
    fi
  done
  for n in "${LEGACY_NAMES[@]}"; do
    if dx test -d "$PLUGDIR/$n"; then say "  $n : OLD PLUGIN still installed (remove with: bash $SELF uninstall $n)"; fi
  done
  if [ "$bad" -eq 1 ]; then say "RESULT    : something is missing (run: bash $SELF)"; exit 3; fi
  say "RESULT    : OK"
}

do_repair() {     # used by the scheduled job: quiet unless it has to act
  [ "$(container_state)" = "healthy" ] || exit 0       # mid-update or stopped: try again next time
  locate
  all_present_installed && exit 0
  echo "$(date '+%F %T') a plugin is missing (probably an update); reinstalling"
  do_install
}

autorepair() {
  case "${1:-}" in
    on)
      [ -d "$CRON_DIR" ] || die "$CRON_DIR not found; cron does not look installed on this server."
      if [ "$CRON_DIR" != /etc/cron.d ] || ! kit_job auto-sync-repair 10 "/bin/bash $SELF repair >> $LOG 2>&1" \
           "document editor plugins: put back after updates" "$CRON_DIR/auto-sync-watch"; then
        printf '%s\n%s\n' 'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin' \
          "*/10 * * * * root /bin/bash $SELF repair >> $LOG 2>&1" > "$CRON_DIR/auto-sync-watch"
        chmod 644 "$CRON_DIR/auto-sync-watch"
      fi
      say "Auto-repair ON: checks every 10 minutes. Log: $LOG"
      say "Keep this script at $SELF (do not move or delete it)."
      ;;
    off)
      rm -f "$CRON_DIR/auto-sync-watch"
      [ "$CRON_DIR" = /etc/cron.d ] && kit_job_off auto-sync-repair
      say "Auto-repair OFF."
      ;;
    *) die "usage: bash $SELF autorepair on|off" ;;
  esac
}

# ---------------------------------------------------------------- main
case "$MODE" in
  autorepair) autorepair "${2:-}"; exit 0 ;;
  install|uninstall|status|repair) ;;
  *) die "unknown command '$MODE'. Use: install | status | uninstall | autorepair on|off" ;;
esac

if ! find_container; then
  if [ "$MODE" = "repair" ]; then exit 0; fi
  die "no running Euro-Office/ONLYOFFICE container found. Run 'docker ps' to see the names, then:  CONTAINER=<name> bash $SELF $MODE"
fi

if command -v flock >/dev/null && [ "$MODE" != "status" ]; then
  exec 9>"$LOCK"
  flock -n 9 || { [ "$MODE" = "repair" ] && exit 0; die "another install is already running."; }
fi

if [ "$MODE" = "repair" ]; then do_repair; exit 0; fi
locate
case "$MODE" in
  install)   do_install ;;
  uninstall) do_uninstall ;;
  status)    do_status ;;
esac
