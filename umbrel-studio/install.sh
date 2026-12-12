#!/bin/bash
# Umbrel Studio installer. Run ON THE SERVER (after: ssh root@<server-ip>).
#
#   bash install.sh                 install or update (safe to repeat; your settings and images are kept)
#   bash install.sh status          is everything in place?
#   bash install.sh uninstall       remove Studio from the dashboard and stop the service (settings kept)
#   bash install.sh uninstall purge also delete your Studio settings and uploaded images
#   bash install.sh autorepair on|off   every 5 min: put Studio back if an Umbrel update removed it
#   ai-console set-pin              (after install) new PIN for Studio's AI Access Console, e.g. if you forgot it
#
# What it does:
#   1. copies the Studio service to /opt/umbrel-studio (settings + images live in /opt/umbrel-studio/data)
#   2. runs it as a system service on port 8790, or STUDIO_PORT=<port> (reachable only through your Cloudflare tunnel)
#   3. runs the app router on port 8791, or ROUTER_PORT=<port>: gives every Umbrel app its own address
#      (https://<app id>.<dashboard domain>/, found automatically, also for apps installed later),
#      asking for the dashboard login where Umbrel would. Needs one wildcard route in the tunnel.
#   4. adds two lines to the dashboard page inside the Umbrel container so it loads Studio
#      (a copy of the original page is kept, and uninstall puts it back)
# Override the container name if needed:  CONTAINER=<name> bash install.sh

set -euo pipefail
SRC="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
HOME_DIR="/opt/umbrel-studio"
SERVICE="umbrel-studio"
# port: STUDIO_PORT if given, else the one the installed service already uses, else 8790
PORT="${STUDIO_PORT:-$(sed -n 's/^Environment=STUDIO_PORT=//p' /etc/systemd/system/umbrel-studio.service 2>/dev/null || true)}"
PORT="${PORT:-8790}"
ROUTER="umbrel-app-router"
RPORT="${ROUTER_PORT:-$(sed -n 's/^Environment=ROUTER_PORT=//p' /etc/systemd/system/umbrel-app-router.service 2>/dev/null || true)}"
RPORT="${RPORT:-8791}"
# Nextcloud's own domain (its icon opens there, not at nextcloud.<dashboard>): CLOUD_DOMAIN, else what the service has
CLOUD="${CLOUD_DOMAIN-$(sed -n 's/^Environment=STUDIO_CLOUD_DOMAIN=//p' /etc/systemd/system/umbrel-studio.service 2>/dev/null || true)}"
CONTAINER="${CONTAINER:-umbrel}"
MARK="<!--umbrel-studio-->"
# Studio's files are loaded with a version in their address (?v=<fingerprint of the files>): a new Studio gets a new
# address, so no saved copy anywhere (Cloudflare, the browser) can keep handing out the old one
studio_ver() { cat "$HOME_DIR/static/studio.js" "$HOME_DIR/static/studio.css" 2>/dev/null | sha1sum | cut -c1-10; }
make_inject() { local v; v=$(studio_ver); INJECT="$MARK<link rel=\"stylesheet\" href=\"/studio/studio.css?v=$v\"><script src=\"/studio/studio.js?v=$v\"></script>"; }
CRON_FILE="/etc/cron.d/umbrel-studio-watch"
# kit 2.15: background jobs go to the kit's one timer (lib/jobs.py) when it is around; otherwise their own cron file
kit_job() {   # kit_job NAME MINUTES COMMAND NOTE OLD_CRON_FILE
  local j
  for j in "$(cd "$(dirname "$0")" 2>/dev/null && pwd)/../lib/jobs.py" /opt/server-kit/lib/jobs.py /etc/server-kit/jobs.py; do
    [ -f "$j" ] && python3 "$j" add "$1" "$2" "$3" --note "$4" --old-cron "$5" && return 0
  done
  return 1
}
kit_job_off() { local j; for j in /etc/server-kit/jobs.py /opt/server-kit/lib/jobs.py; do [ -f "$j" ] && { python3 "$j" remove "$1"; return 0; }; done; return 0; }
kit_job_has() { [ -f "/etc/server-kit/jobs.d/$1" ]; }
MODE="${1:-install}"

say() { echo "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
command -v docker >/dev/null || die "docker not found. Run this on the server (after ssh root@...)."
command -v python3 >/dev/null || die "python3 not found on the server."

find_index() {
  docker ps --format '{{.Names}}' | grep -qx "$CONTAINER" || die "container '$CONTAINER' is not running (docker ps shows the names; use CONTAINER=<name>)."
  INDEX=""
  for f in /opt/umbreld/ui/index.html /opt/umbreld/source/ui/dist/index.html; do
    if docker exec "$CONTAINER" test -f "$f" 2>/dev/null; then INDEX="$f"; break; fi
  done
  if [ -z "$INDEX" ]; then
    INDEX=$(docker exec "$CONTAINER" sh -c 'find / -xdev -path "*umbreld*" -name index.html -not -path "*/node_modules/*" 2>/dev/null | head -1' || true)
  fi
  [ -n "$INDEX" ] || die "could not find the dashboard page inside '$CONTAINER'. Nothing was changed."
}

has_mark() { docker exec "$CONTAINER" grep -qF "$MARK" "$INDEX"; }
injected() { make_inject; docker exec "$CONTAINER" grep -qF "$INJECT" "$INDEX"; }   # the current version is loaded

inject() {
  find_index
  if injected; then say "Dashboard already loads Studio."; return 0; fi
  docker exec "$CONTAINER" sh -c "test -e '$INDEX.studio-orig' || cp -p '$INDEX' '$INDEX.studio-orig'"
  local tmp; tmp=$(mktemp)
  docker cp "$CONTAINER:$INDEX" "$tmp" >/dev/null
  python3 -I - "$tmp" "$INJECT" "$MARK" <<'PYEOF'
import re, sys
p, inject, mark = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(p, encoding="utf-8").read()
old = re.compile(re.escape(mark) + r'<link[^>]*/studio/studio\.css[^>]*>\s*<script[^>]*/studio/studio\.js[^>]*></script>')
if old.search(s):                      # an older Studio version: swap its lines for the current ones
    s = old.sub(lambda m: inject, s, count=1)
else:
    m = re.search(r"<head[^>]*>", s, re.I)
    if not m:
        sys.exit("no <head> tag")
    s = s[:m.end()] + inject + s[m.end():]
open(p, "w", encoding="utf-8").write(s)
PYEOF
  chmod 644 "$tmp"
  docker cp "$tmp" "$CONTAINER:$INDEX" >/dev/null
  rm -f "$tmp"
  injected || die "could not add Studio to the dashboard page."
  say "Dashboard now loads Studio (version $(studio_ver))."
}

uninject() {
  find_index
  if ! has_mark; then say "Dashboard does not load Studio (nothing to remove)."; return 0; fi
  local tmp; tmp=$(mktemp)
  docker cp "$CONTAINER:$INDEX" "$tmp" >/dev/null
  python3 -I - "$tmp" "$MARK" <<'PYEOF'
import re, sys
p, mark = sys.argv[1], sys.argv[2]
s = open(p, encoding="utf-8").read()
s = re.sub(re.escape(mark) + r'<link[^>]*/studio/studio\.css[^>]*>\s*<script[^>]*/studio/studio\.js[^>]*></script>', "", s)
open(p, "w", encoding="utf-8").write(s)
PYEOF
  chmod 644 "$tmp"
  docker cp "$tmp" "$CONTAINER:$INDEX" >/dev/null
  rm -f "$tmp"
  say "Studio removed from the dashboard page."
}

service_up() { systemctl is-active --quiet "$SERVICE"; }
router_up() { systemctl is-active --quiet "$ROUTER"; }
app_names() { python3 -I "$HOME_DIR/app_router.py" apps 2>/dev/null | sed -n 's/^  "\([^"]*\)": {$/\1/p' | tr '\n' ' '; }

install_service() {
  mkdir -p "$HOME_DIR/static" "$HOME_DIR/data/media" "$HOME_DIR/data/app-icons"
  install -m 755 "$SRC/server.py" "$HOME_DIR/server.py"
  install -m 755 "$SRC/app_router.py" "$HOME_DIR/app_router.py"
  install -m 755 "$SRC/ai_console.py" "$HOME_DIR/ai_console.py"
  install -m 644 "$SRC/supercharge.py" "$HOME_DIR/supercharge.py"   # kit 2.26: used by the app router
  install -m 644 "$SRC/ai_guide.py" "$HOME_DIR/ai_guide.py"         # kit 2.33: the guide for any AI (Supercharge)
  rm -f "$HOME_DIR/app_builds.py"   # the native-app tab of kit 2.6, removed again in 2.7
  # the AI Access Console's command for the server (status, off, set-pin when the PIN is forgotten, ...)
  mkdir -p /var/lib/umbrel-studio/ai-console && chmod 700 /var/lib/umbrel-studio /var/lib/umbrel-studio/ai-console
  printf '#!/bin/sh\n# AI Access Console (Umbrel Studio): ai-console help\nexec /usr/bin/python3 %s/ai_console.py "$@"\n' "$HOME_DIR" > /usr/local/bin/ai-console
  chmod 755 /usr/local/bin/ai-console
  install -m 644 "$SRC/static/studio.js" "$HOME_DIR/static/studio.js"
  install -m 644 "$SRC/static/studio.css" "$HOME_DIR/static/studio.css"
  install -m 644 "$SRC/static/sw.js" "$HOME_DIR/static/sw.js"
  install -m 644 "$SRC/static/immich-extras.js" "$HOME_DIR/static/immich-extras.js"
  install -m 644 "$SRC/static/immich-extras.css" "$HOME_DIR/static/immich-extras.css"
  install -m 644 "$SRC/static/wealthfolio-extras.js" "$HOME_DIR/static/wealthfolio-extras.js"
  install -m 644 "$SRC/static/wealthfolio-extras.css" "$HOME_DIR/static/wealthfolio-extras.css"
  install -m 755 "$SRC/install.sh" "$HOME_DIR/install.sh"
  cat > "/etc/systemd/system/$SERVICE.service" <<EOF
[Unit]
Description=Umbrel Studio
After=network-online.target docker.service

[Service]
Environment=STUDIO_HOME=$HOME_DIR
Environment=STUDIO_PORT=$PORT
Environment=STUDIO_CLOUD_DOMAIN=$CLOUD
Environment=ROUTER_PORT=$RPORT
ExecStart=/usr/bin/python3 $HOME_DIR/server.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable "$SERVICE" >/dev/null 2>&1
  systemctl restart "$SERVICE"
  sleep 2
  service_up || die "the Studio service did not start. Check: journalctl -u $SERVICE -n 30"
  curl -fsS --max-time 5 "http://127.0.0.1:$PORT/studio/api/health" >/dev/null || die "the Studio service is running but not answering on port $PORT."
  say "Studio service running on port $PORT."
}

install_router() {
  cat > "/etc/systemd/system/$ROUTER.service" <<EOF
[Unit]
Description=Umbrel Studio app router (an address for every app)
After=network-online.target docker.service

[Service]
Environment=STUDIO_HOME=$HOME_DIR
Environment=ROUTER_PORT=$RPORT
ExecStart=/usr/bin/python3 $HOME_DIR/app_router.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable "$ROUTER" >/dev/null 2>&1
  systemctl restart "$ROUTER"
  local i ok=""
  for i in $(seq 1 20); do       # give it up to 20 s: a busy server can be slow to start Python
    if curl -fsS --max-time 2 "http://127.0.0.1:$RPORT/__studio_router_health" >/dev/null 2>&1; then ok=1; break; fi
    sleep 1
  done
  router_up || die "the app router did not start. Check: journalctl -u $ROUTER -n 30"
  [ -n "$ok" ] || die "the app router is running but not answering on port $RPORT. Check: journalctl -u $ROUTER -n 30"
  sleep 2                        # let it finish its first look at the apps, for the list below
  say "App router running on port $RPORT. Apps found: $(app_names)"
}

case "$MODE" in
  install)
    say "1/3 Installing the Studio service ..."
    install_service
    say "2/3 Starting the app router ..."
    install_router
    say "3/3 Adding Studio to the dashboard ..."
    inject
    say "SUCCESS. Open your dashboard, press Ctrl+F5, then Settings > Umbrel Studio."
    say "The Cloudflare tunnel needs these routes (cloudflare-ready/1-tunnel-routes.txt has them filled in):"
    say "  ${STUDIO_DOMAIN:-<dashboard domain>}    path ^/studio/   ->  http://<server-ip>:$PORT"
    say "  *.${STUDIO_DOMAIN:-<dashboard domain>}  (subdomain *)    ->  http://<server-ip>:$RPORT   (app addresses)"
    ;;
  status)
    find_index
    if service_up; then say "Service  : running (port $PORT)"; else say "Service  : NOT running"; fi
    if router_up; then say "Router   : running (port $RPORT). Apps: $(app_names)"
    else say "Router   : NOT running (apps fall back to their blocked ports)"; fi
    if injected; then say "Dashboard: loads Studio, current version $(studio_ver) ($INDEX in $CONTAINER)"
    elif has_mark; then say "Dashboard: loads an older Studio version (bash install.sh repairs it)"
    else say "Dashboard: does NOT load Studio"; fi
    [ -x /usr/local/bin/ai-console ] && say "AI console: $(/usr/local/bin/ai-console status | head -1 | sed 's/^AI Access Console: //')"
    { [ -f "$CRON_FILE" ] || kit_job_has studio-repair; } && say "Autorepair: on" || say "Autorepair: off"
    say "Data     : $HOME_DIR/data ($(ls "$HOME_DIR/data/media" 2>/dev/null | wc -l) images)"
    ;;
  repair)   # used by the scheduled job: quiet unless it acts
    if ! service_up; then echo "$(date '+%F %T') service down, restarting"; systemctl restart "$SERVICE" || true; fi
    if [ -f "/etc/systemd/system/$ROUTER.service" ] && ! router_up; then echo "$(date '+%F %T') app router down, restarting"; systemctl restart "$ROUTER" || true; fi
    if docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
      find_index
      if ! has_mark; then echo "$(date '+%F %T') dashboard lost Studio (probably an update); adding it back"; inject
      elif ! injected; then echo "$(date '+%F %T') Studio's files changed; loading the new version"; inject; fi
    fi
    ;;
  uninstall)
    uninject || true
    systemctl disable --now "$SERVICE" "$ROUTER" >/dev/null 2>&1 || true
    /usr/local/bin/ai-console off >/dev/null 2>&1 || true
    rm -f "/etc/systemd/system/$SERVICE.service" "/etc/systemd/system/$ROUTER.service" "$CRON_FILE" /usr/local/bin/ai-console
    kit_job_off studio-repair
    systemctl daemon-reload
    if [ "${2:-}" = "purge" ]; then rm -rf "$HOME_DIR" /var/lib/umbrel-studio/ai-console; say "Studio and all its settings and images deleted."
    else rm -f "$HOME_DIR/server.py" "$HOME_DIR/app_router.py" "$HOME_DIR/ai_console.py" "$HOME_DIR/supercharge.py" "$HOME_DIR/ai_guide.py"; rm -rf "$HOME_DIR/static"; say "Studio removed. Your settings and images are kept in $HOME_DIR/data (add 'purge' to delete them)."; fi
    say "Press Ctrl+F5 on the dashboard."
    ;;
  autorepair)
    case "${2:-}" in
      on)  if ! kit_job studio-repair 5 "/bin/bash $HOME_DIR/install.sh repair >> /var/log/umbrel-studio-watch.log 2>&1" \
                  "Studio auto-repair: service, app router, dashboard loading Studio" "$CRON_FILE"; then
             printf '%s\n%s\n' 'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin' \
               "*/5 * * * * root /bin/bash $HOME_DIR/install.sh repair >> /var/log/umbrel-studio-watch.log 2>&1" > "$CRON_FILE"
             chmod 644 "$CRON_FILE"
           fi
           say "Studio auto-repair ON (checks every 5 minutes)." ;;
      off) rm -f "$CRON_FILE"; kit_job_off studio-repair; say "Studio auto-repair OFF." ;;
      *)   die "usage: bash install.sh autorepair on|off" ;;
    esac
    ;;
  *) die "unknown command '$MODE'. Use: install | status | uninstall [purge] | autorepair on|off" ;;
esac
