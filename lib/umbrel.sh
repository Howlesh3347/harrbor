# shellcheck shell=bash
# Helpers about UmbrelOS itself: its compose file and version, its own command line (umbreld client), its apps.
# Sourced by setup.sh; uses the helpers in setup.sh (say, ok, warn, bad, running, find_container...).

umbrel_compose_image() { awk '/^[[:space:]]*image:/{print $2; exit}' /opt/umbrel/docker-compose.yml 2>/dev/null; }
running_umbrel_digest() {   # dockurr/umbrel@sha256:... of the image the umbrel container runs
  local id; id=$(docker inspect -f '{{.Image}}' umbrel 2>/dev/null) || return 1
  docker image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$id" 2>/dev/null | grep -m1 '^dockurr/umbrel@sha256:'
}
set_compose_image() {   # set_compose_image <image>   (keeps a dated copy of the old file)
  cp -p /opt/umbrel/docker-compose.yml "/opt/umbrel/docker-compose.yml.before-$(date +%Y%m%d-%H%M%S)"
  sed -i "0,/^\([[:space:]]*image:\).*/s||\1 $1|" /opt/umbrel/docker-compose.yml
}
restart_umbrel() {   # recreate the umbrel container from the compose file, wait for it, put Studio back
  (cd /opt/umbrel && docker compose up -d >>"$LOG_FILE" 2>&1) || { bad "could not start Umbrel (see $LOG_FILE)"; return 1; }
  wait_umbrel_web 300 || { bad "Umbrel did not come back within 5 minutes: docker logs umbrel"; return 1; }
  [ -x /opt/umbrel-studio/install.sh ] && bash /opt/umbrel-studio/install.sh repair >>"$LOG_FILE" 2>&1 && ok "Studio put back into the dashboard"
  return 0
}
wait_umbrel_web() {   # wait_umbrel_web <seconds>: until the dashboard answers on port 80
  local t=0
  until curl -s -o /dev/null --max-time 5 http://127.0.0.1:80/; do t=$((t+5)); [ $t -ge "${1:-300}" ] && return 1; sleep 5; done
  return 0
}

# ---- Umbrel's own command line (umbreld client) for the account and app installs
# umbrelOS starts its engine differently in different builds; find a way that answers and remember it
# (dockurr/umbrel 2.0.1 runs: node /opt/umbreld/node_modules/.bin/tsx /opt/umbreld/source/cli.ts --data-directory /opt/umbrel/data;
#  the client reads <UMBREL_DATA_DIR>/secrets/auth/system-token and talks to http://localhost/trpc inside the container)
UMBRELD_CANDIDATES=(
  "UMBREL_DATA_DIR=/opt/umbrel/data node /opt/umbreld/node_modules/.bin/tsx /opt/umbreld/source/cli.ts"
  "UMBREL_DATA_DIR=/data node /opt/umbreld/node_modules/.bin/tsx /opt/umbreld/source/cli.ts"
  "umbreld"
)
UMBRELD=""
find_umbreld() {
  [ -n "$UMBRELD" ] && return 0
  local c out
  for c in ${UMBRELD_CMD:+"$UMBRELD_CMD"} "${UMBRELD_CANDIDATES[@]}"; do
    out=$(docker exec umbrel sh -c "$c client user.exists.query" 2>/dev/null | tail -1)
    if [[ "$out" =~ ^(true|false)$ ]]; then UMBRELD="$c"; return 0; fi
  done
  return 1
}
uc() {   # uc <procedure> [--arg value ...]  Umbrel's own command line, e.g.  uc apps.install.mutate --appId nextcloud
  find_umbreld || { echo "umbreld-not-found"; return 1; }
  local a q=""
  for a in "$@"; do q="$q '${a//\'/\'\\\'\'}'"; done
  docker exec umbrel sh -c "$UMBRELD client$q" 2>&1 | tail -n 20
}
# Is Ubuntu installing something right now? Ask who holds its package locks. (Not by process name: Ubuntu 24.04
# always runs unattended-upgrade-shutdown, whose short name "unattended-upgr" looks like a running update.)
apt_busy() {
  if command -v fuser >/dev/null 2>&1; then
    fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock >/dev/null 2>&1
  else
    pgrep -x 'apt|apt-get|dpkg' >/dev/null 2>&1
  fi
}
jstr() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }   # a value Umbrel reads as text, never as a list or number
uc_works() { uc user.exists.query 2>/dev/null | tail -1 | grep -qE '^(true|false)$'; }
app_running() { docker ps --format '{{.Names}}' 2>/dev/null | grep -q "^$1[_-]"; }
wanted_apps() {   # installer 1's apps: versions.lock's list without the team office (kit 2.19: that is its own module)
  local a out=()
  for a in $UMBREL_APPS; do [[ "$a" =~ ^(nextcloud|onlyoffice) ]] || out+=("$a"); done
  echo "${out[*]:-}"
}
team_apps() {   # the team office apps in versions.lock (Nextcloud, ONLYOFFICE)
  local a out=()
  for a in $UMBREL_APPS; do [[ "$a" =~ ^(nextcloud|onlyoffice) ]] && out+=("$a"); done
  echo "${out[*]:-nextcloud onlyoffice-nextcloud}"
}
install_apps() {   # install_apps <app id>... : installs the missing ones from Umbrel's App Store; 0 = all running
  local a fails=0 t
  running umbrel || { warn "Umbrel is not running yet (step: umbrel)"; return 2; }
  uc_works || { warn "Umbrel's command line does not answer: install these from the App Store by hand: $*"; return 2; }
  uc user.exists.query | grep -q '^true' || { warn "create your Umbrel account first (step: account)"; return 2; }
  for a in "$@"; do
    if app_running "$a"; then ok "$a is installed"; continue; fi
    say "  ...  installing $a (a few minutes; big apps like Nextcloud take longer)"
    uc apps.install.mutate --appId "$a" >>"$LOG_FILE" 2>&1 || true
    t=0; until app_running "$a" || [ $t -ge 1200 ]; do sleep 10; t=$((t+10)); done
    if app_running "$a"; then ok "$a installed"; else bad "$a did not start within 20 minutes (Umbrel > App Store shows why)"; fails=1; fi
  done
  app_versions_report "$@"
  return $fails
}
app_versions_report() {   # the App Store installs its current version of each app; say where that differs from the tested one
  local pair id want have
  for pair in $APP_VERSIONS; do
    id="${pair%%=*}"; want="${pair#*=}"
    case " $* " in *" $id "*) ;; *) continue ;; esac
    have=$(grep -m1 '^version' "/opt/umbrel/data/app-data/$id/umbrel-app.yml" 2>/dev/null | sed 's/^version:[[:space:]]*//; s/"//g')
    [ -n "$have" ] || continue
    [ "$have" = "$want" ] && ok "$id $have (the tested version)" || warn "$id is $have (tested with $want); usually fine, newer apps keep working"
  done
}
tunnel_connector() { find_container 'cloudflared.*connector'; }
TUNNEL_TOKEN_PATH=/opt/umbrel/data/app-data/cloudflared/data/token   # the Cloudflare Tunnel app reads its token here
set_tunnel_token() {   # set_tunnel_token <file with the token>: give it to the Cloudflare Tunnel app and restart its connector
  [ -d "$(dirname "$TUNNEL_TOKEN_PATH")" ] || return 1
  [ -f "$TUNNEL_TOKEN_PATH" ] && cp -p "$TUNNEL_TOKEN_PATH" "$SECRET_DIR/tunnel-token.before-$(date +%Y%m%d-%H%M%S)" 2>/dev/null
  local owner; owner=$(stat -c %u:%g "$(dirname "$TUNNEL_TOKEN_PATH")")
  ( umask 077; tr -d '[:space:]' < "$1" > "$TUNNEL_TOKEN_PATH" ) && chown "$owner" "$TUNNEL_TOKEN_PATH" 2>/dev/null
  docker restart cloudflared_connector_1 cloudflared_web_1 >>"$LOG_FILE" 2>&1
}
tunnel_connected() { local c; c=$(tunnel_connector); [ -n "$c" ] && docker logs "$c" 2>&1 | grep -q "Registered tunnel connection"; }

update_umbrel() {
  head1 "Update UmbrelOS"
  running umbrel || { bad "Umbrel is not running"; return 1; }
  local cur new
  cur=$(running_umbrel_digest)
  say "  checking for a newer UmbrelOS..."
  docker pull -q dockurr/umbrel:latest >>"$LOG_FILE" 2>&1 || { bad "could not reach Docker Hub"; return 1; }
  new=$(docker image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' dockurr/umbrel:latest | grep -m1 '^dockurr/umbrel@sha256:')
  if [ "$new" = "$cur" ]; then ok "you already run the newest UmbrelOS"; return 0; fi
  YESNO_H=16 yesno "A newer UmbrelOS is available.

  now:  ${cur#*@}
  new:  ${new#*@}

Studio and the app router are made for the current one. Before saying yes:
  - Studio > Backup > Download backup (and Download installers)
  - a server snapshot in the Contabo panel, if you have one

Update now? (Umbrel restarts, 2-3 minutes)" || { say "  not updated"; return 0; }
  set_compose_image "$new"
  restart_umbrel || return 1
  sed -i "s|^UMBREL_IMAGE=.*|UMBREL_IMAGE=\"$new\"|" "$LOCK_FILE" 2>/dev/null || true
  ok "UmbrelOS updated and pinned to ${new#*@}. Check the dashboard; if anything is wrong: setup.sh install pin  goes back"
  say "  (the old version is still in versions.lock's history: /opt/umbrel/docker-compose.yml.before-*)"
}
