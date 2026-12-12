#!/bin/bash
# =====================================================================================================
#  Server Kit: UmbrelOS + Nextcloud + ONLYOFFICE + Umbrel Studio, on one Ubuntu VPS behind Cloudflare
# =====================================================================================================
#  Run ON THE SERVER as root (after: ssh root@<server-ip>):
#
#     bash /root/server-kit/setup.sh               the menu (tick what you want, it does the rest)
#     bash /root/server-kit/setup.sh status        what is installed right now
#     bash /root/server-kit/setup.sh checklist     the steps you do by hand (Contabo, Cloudflare, Umbrel)
#     bash /root/server-kit/setup.sh settings      change server IP, domains, ports (asks, then saves)
#     bash /root/server-kit/setup.sh cloudflare    the Cloudflare settings, filled in with your values
#     bash /root/server-kit/setup.sh install <step> [<step> ...]    no menu, e.g.:  install studio plugins
#     bash /root/server-kit/setup.sh update-umbrel   move to a newer UmbrelOS on purpose (pinned otherwise)
#     bash /root/server-kit/setup.sh report          the server's versions and health (to share when asking for help)
#     bash /root/server-kit/setup.sh versions        saved versions;  save-version [name];  go-back <id>
#  (The same, with buttons: Studio > Updates.)
#
#  The two installers:  1-install-base.sh (UmbrelOS + Nextcloud + ONLYOFFICE)  and  2-install-custom.sh (all our changes)
#  Steps: one file each in steps/ (bash setup.sh steps  lists them). Adding a feature = adding a file: DEVELOPING.md
#  Every step is safe to run again. Steps that need something done by hand first say so and are skipped.
#  Settings (server IP, domains, ports) are asked on the first run and kept in /etc/server-kit.conf.
#  Every save also writes ready-to-paste Cloudflare settings to <kit>/cloudflare-ready/.
# =====================================================================================================

set -u   # (no pipefail: "grep -q" ends pipes early on purpose)
KIT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]:-$0}")")" && pwd)"
CONF_FILE="${SERVER_KIT_CONF:-/etc/server-kit.conf}"
LOG_FILE="${SERVER_KIT_LOG:-/var/log/server-kit.log}"
KIT_VERSION="2.38.0 (2026-12-12)"

# The steps live in steps/<n>-<name>/*.sh, one file per feature, found automatically (see DEVELOPING.md).
# Each file calls register_step <id> <installer 1|2> <order> "<title>" and defines step_<id>.
declare -A TITLE=() STEP_INSTALLER=() STEP_ORDER=() STEP_FILE=()
ALL_STEPS=(); BASE_STEPS=(); CUSTOM_STEPS=()
register_step() {
  local id="$1" inst="$2" order="$3" title="$4"
  [[ "$id" =~ ^[a-z][a-z0-9_]*$ ]] || { echo "bad step id '$id' in ${BASH_SOURCE[1]}" >&2; return 1; }
  TITLE[$id]="$title"; STEP_INSTALLER[$id]="$inst"; STEP_ORDER[$id]="$order"; STEP_FILE[$id]="${BASH_SOURCE[1]}"
}
# kit 2.19 (modules): every step is also a module the Setup wizard can show. Optional extra facts, one call per step:
#   module_info <id> group=<base|look|apps|team|cloudflare|advanced> apps="<umbrel app ids>" needs="<step ids>"
#                    conf="<settings that must be set>" secret="<cloudflare>" desc="<one line for the card>"
# and an optional check_<id> function that prints "installed" when the feature is in place (else "absent").
# setup.sh modules [--json] turns these into each module's state: installed, update, available, needs_app,
# needs_setting, needs_key or needs_module (see module_state).
declare -A M_GROUP=() M_APPS=() M_NEEDS=() M_CONF=() M_SECRET=() M_DESC=()
MODULE_DIR="${SERVER_KIT_MODULE_DIR:-/var/lib/server-kit/modules}"    # one file per installed module: "<kit version> <UTC time>"
module_info() {
  local id="$1" kv; shift
  for kv in "$@"; do
    case "$kv" in
      group=*) M_GROUP[$id]="${kv#*=}" ;; apps=*) M_APPS[$id]="${kv#*=}" ;; needs=*) M_NEEDS[$id]="${kv#*=}" ;;
      conf=*) M_CONF[$id]="${kv#*=}" ;; secret=*) M_SECRET[$id]="${kv#*=}" ;; desc=*) M_DESC[$id]="${kv#*=}" ;;
      *) echo "module_info $id: unknown key '${kv%%=*}' in ${BASH_SOURCE[1]}" >&2; return 1 ;;
    esac
  done
}
kit_ver() { echo "${KIT_VERSION%% *}"; }
record_module() { mkdir -p "$MODULE_DIR" 2>/dev/null && echo "$(kit_ver) $(date -u +%FT%TZ)" > "$MODULE_DIR/$1" 2>/dev/null; return 0; }
module_state() {   # module_state <id> -> "<state> [detail]"
  local id="$1" c rec a v n st
  if declare -F "check_$id" >/dev/null; then c=$("check_$id" 2>/dev/null) || c=absent; else c=unknown; fi
  rec=$(cut -d' ' -f1 "$MODULE_DIR/$id" 2>/dev/null)
  # kits before 2.19 recorded nothing: a step that finished "done" in the kit's log counts as installed (version unknown)
  if [ "$c" = unknown ] && [ -z "$rec" ] && [ -f "$LOG_FILE" ] && grep -F -- "${TITLE[$id]}" "$LOG_FILE" 2>/dev/null | grep -q ' done$'; then
    echo "update earlier"; return 0
  fi
  if [ "$c" = installed ] || { [ "$c" = unknown ] && [ -n "$rec" ]; }; then
    if [ -n "$rec" ] && [ "$rec" != "$(kit_ver)" ]; then echo "update $rec"; else echo "installed ${rec:-}"; fi
    return 0
  fi
  for v in ${M_CONF[$id]:-}; do [ -n "${!v:-}" ] || { echo "needs_setting $v"; return 0; }; done
  for v in ${M_SECRET[$id]:-}; do
    case "$v" in cloudflare) HAS_CF || { echo "needs_key cloudflare"; return 0; } ;; esac
  done
  for n in ${M_NEEDS[$id]:-}; do
    st=$(module_state "$n"); case "$st" in installed*|update*) ;; *) echo "needs_module $n"; return 0 ;; esac
  done
  for a in ${M_APPS[$id]:-}; do app_running "$a" || { echo "needs_app $a"; return 0; }; done
  echo available
}
list_modules() {   # list_modules [--json]
  local id st
  if [ "${1:-}" = --json ]; then
    for id in "${ALL_STEPS[@]}"; do
      st=$(module_state "$id")
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "${STEP_INSTALLER[$id]}" "${M_GROUP[$id]:-}" "${st%% *}" \
        "$( [ "${st#* }" != "$st" ] && echo "${st#* }")" "${TITLE[$id]}" "${M_DESC[$id]:-}" "${M_APPS[$id]:-}" "${M_NEEDS[$id]:-}"
    done | KITV="$(kit_ver)" python3 -c '
import sys, json, os
keys = ["id", "installer", "group", "state", "detail", "title", "desc", "apps", "needs"]
mods = []
for line in sys.stdin.read().splitlines():
    d = dict(zip(keys, line.split("\t")))
    d["installer"] = int(d["installer"]); d["apps"] = d["apps"].split(); d["needs"] = d.get("needs", "").split()   # kit 2.27: for the wizard
    mods.append(d)
print(json.dumps({"kit": os.environ["KITV"], "modules": mods}, indent=1))'
  else
    head1 "Modules (kit $(kit_ver))"
    for id in "${ALL_STEPS[@]}"; do printf '  %-12s %-28s %s\n' "$id" "$(module_state "$id")" "${TITLE[$id]}"; done
  fi
}
load_steps() {
  local f id
  for f in "$KIT"/lib/*.sh "$KIT"/steps/*/*.sh; do [ -f "$f" ] && [ "${f##*/}" != cf-firewall.sh ] && . "$f"; done
  while read -r _ _ id; do
    [ -n "$id" ] || continue
    declare -F "step_$id" >/dev/null || { echo "step '$id' (${STEP_FILE[$id]}) has no step_$id function" >&2; continue; }
    ALL_STEPS+=("$id")
    case "${STEP_INSTALLER[$id]}" in 1) BASE_STEPS+=("$id") ;; 2) CUSTOM_STEPS+=("$id") ;; esac
  done < <(for id in "${!TITLE[@]}"; do echo "${STEP_INSTALLER[$id]} ${STEP_ORDER[$id]} $id"; done | sort -k1,1n -k2,2n)
}
declare -A RESULT=()

# ----------------------------------------------------------------------------------- small helpers
say()  { echo "$*" | tee -a "$LOG_FILE"; }
head1() { echo; say "=== $* ==="; }
ok()   { say "  OK    $*"; }
warn() { say "  NOTE  $*"; }
bad()  { say "  FAIL  $*"; }
have() { command -v "$1" >/dev/null 2>&1; }
running() { have docker && docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }
find_container() {   # first running container whose name or image matches (regex, case-insensitive)
  have docker || return 1
  docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null | awk -v re="$1" 'tolower($0) ~ re {print $1; exit}'
}
NC_CONTAINER() { local c; c=$(find_container 'nextcloud_web|^nextcloud[_-]app'); [ -n "$c" ] && echo "$c"; }
OO_CONTAINER() { local c; c=$(find_container 'onlyoffice/documentserver|documentserver'); [ -n "$c" ] && echo "$c"; }

[ "$(id -u)" = 0 ] || { echo "Please run as root (log in with: ssh root@<server-ip>)."; exit 1; }
touch "$LOG_FILE" 2>/dev/null || LOG_FILE=/dev/null
echo "----- $(date '+%F %T') setup.sh $* -----" >> "$LOG_FILE"

# ----------------------------------------------------------------------------------- settings
# Everything that changes from one server to another. The defaults are the values of the server this
# kit was made on; the first run asks for each one.
load_conf() {
  SERVER_IP=""; DASH_DOMAIN="harrbor.com"; CLOUD_DOMAIN="urbanscape.space"; OFFICE_HOST=""
  TUNNEL_NAME="vps"; NC_PORT=8081; OO_PORT=5672; STUDIO_PORT=8790; ROUTER_PORT=8791
  EDGE_WORKER="yes"; ORIGIN_MODE="tunnel"; IMMICH_ML="off"
  # shellcheck disable=SC1090
  if [ -f "$CONF_FILE" ]; then . "$CONF_FILE"
  elif [ -f "$KIT/saved-settings.conf" ]; then . "$KIT/saved-settings.conf"   # from Studio's "Download installers": the old server's answers as defaults
    SERVER_IP=""   # but this server's own IP, found below
  fi
  [ -n "$SERVER_IP" ] || SERVER_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
  if [ -n "$CLOUD_DOMAIN" ] && [ -z "$OFFICE_HOST" ]; then OFFICE_HOST="office.$CLOUD_DOMAIN"; fi
  [ -n "$CLOUD_DOMAIN" ] || OFFICE_HOST=""
}
save_conf() {
  cat > "$CONF_FILE" <<EOF
# Server Kit settings. Change them with:  bash $KIT/setup.sh settings
SERVER_IP="$SERVER_IP"
DASH_DOMAIN="$DASH_DOMAIN"
CLOUD_DOMAIN="$CLOUD_DOMAIN"      # empty = this server has no team Nextcloud
OFFICE_HOST="$OFFICE_HOST"
TUNNEL_NAME="$TUNNEL_NAME"
NC_PORT=$NC_PORT                  # Nextcloud's port (Umbrel app)
OO_PORT=$OO_PORT                  # ONLYOFFICE Docs' port (Umbrel app)
STUDIO_PORT=$STUDIO_PORT          # Umbrel Studio service
ROUTER_PORT=$ROUTER_PORT          # app router: https://<app>.$DASH_DOMAIN/
EDGE_WORKER="$EDGE_WORKER"            # yes = Cloudflare answers the dashboard page and App Store list from nearby
ORIGIN_MODE="$ORIGIN_MODE"            # direct = Cloudflare connects to this server itself (faster); tunnel = through the tunnel
IMMICH_ML="$IMMICH_ML"                # off = Immich without face recognition and smart search (lighter); on = Immich's default
EOF
  render_cloudflare
}
HAS_TEAM() { [ -n "$CLOUD_DOMAIN" ]; }

# The tested versions (versions.lock, made by Studio's "Download installers" or by hand). UmbrelOS is pinned
# to an exact image fingerprint so it only changes when you choose to (setup.sh update-umbrel).
LOCK_FILE="$KIT/versions.lock"
UMBREL_IMAGE=""; UMBREL_VERSION=""; UMBREL_APPS="cloudflared nextcloud onlyoffice-nextcloud"; APP_VERSIONS=""; LOCK_MADE=""
# shellcheck disable=SC1090
[ -f "$LOCK_FILE" ] && . "$LOCK_FILE"
SECRET_DIR=/root/.server-kit              # secrets live here only (0700), never in the kit or its bundles
CF_TOKEN_FILE="$SECRET_DIR/cloudflare-api-token"
TUNNEL_TOKEN_FILE="$SECRET_DIR/tunnel-token"
cf_token() { if [ -n "${CF_API_TOKEN:-}" ]; then echo "$CF_API_TOKEN"; elif [ -s "$CF_TOKEN_FILE" ]; then cat "$CF_TOKEN_FILE"; fi; }
HAS_CF() { [ -n "$(cf_token)" ]; }
cf() {   # cf <command> [args]  runs the Cloudflare helper with the saved (or given) API token
  CF_API_TOKEN="$(cf_token)" python3 "$KIT/lib/cloudflare.py" "$@" --conf "$CONF_FILE" 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  return "${PIPESTATUS[0]}"
}
no_team() { warn "this server has no team domain set (Nextcloud parts are off). To add one: bash $KIT/setup.sh settings"; return 2; }
kept_kit() { if [ -f /opt/server-kit/setup.sh ]; then echo /opt/server-kit; else echo "$KIT"; fi; }   # where scheduled jobs run the kit from
load_conf

# ----------------------------------------------------------------------------------- menus
# whiptail draws the tick-box menus; without it a plain numbered menu is used instead
UI=text; have whiptail && [ -t 0 ] && [ -t 1 ] && UI=whiptail

menu() {   # menu "title" "text" tag1 label1 tag2 label2 ...  -> prints chosen tag
  local title="$1" text="$2"; shift 2
  if [ "$UI" = whiptail ]; then
    whiptail --title "$title" --menu "$text" 20 78 10 "$@" 3>&1 1>&2 2>&3
    return
  fi
  echo >&2; echo "== $title ==" >&2; echo "$text" >&2; local i=1 tags=()
  while [ $# -gt 0 ]; do echo "  $i) $2" >&2; tags+=("$1"); shift 2; i=$((i+1)); done
  local n
  while true; do
    read -r -p "Number: " n || return 1
    if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#tags[@]}" ]; then echo "${tags[$((n-1))]}"; return 0; fi
    echo "Please type a number from 1 to ${#tags[@]}." >&2
  done
}

checklist() {   # checklist "title" "text" tag1 label1 on|off ...  -> prints chosen tags (space separated)
  local title="$1" text="$2"; shift 2
  if [ "$UI" = whiptail ]; then
    whiptail --title "$title" --separate-output --checklist "$text" 22 78 12 "$@" 3>&1 1>&2 2>&3 | tr '\n' ' '
    return
  fi
  echo >&2; echo "== $title ==" >&2; echo "$text" >&2; local i=1 tags=() defs=()
  while [ $# -gt 0 ]; do
    local mark=" "; [ "$3" = on ] && { mark="x"; defs+=("$i"); }
    echo "  $i) [$mark] $2" >&2; tags+=("$1"); shift 3; i=$((i+1))
  done
  local pick; read -r -p "Numbers separated by spaces, e.g. 1 2 5 (Enter = the ticked ones, 0 = none): " pick || pick=0
  [ -z "$pick" ] && pick="${defs[*]:-}"
  local out=() n
  for n in $pick; do [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#tags[@]}" ] && out+=("${tags[$((n-1))]}"); done
  echo "${out[*]:-}"
}

ask() {   # ask "question" "default" -> prints answer
  if [ "$UI" = whiptail ]; then whiptail --title "Server Kit" --inputbox "$1" 10 78 "$2" 3>&1 1>&2 2>&3; return; fi
  local a; read -r -p "$1 [$2]: " a; echo "${a:-$2}"
}

yesno() {   # yesno "question"  -> 0 = yes
  if [ "$UI" = whiptail ]; then whiptail --title "Server Kit" --yesno "$1" "${YESNO_H:-12}" 78; return; fi
  local a; read -r -p "$1 [y/N]: " a; [[ "$a" =~ ^[Yy] ]]
}

ask_secret() {   # ask_secret "question" -> prints answer (not shown while typing)
  if [ "$UI" = whiptail ]; then whiptail --title "Server Kit" --passwordbox "$1" 10 78 3>&1 1>&2 2>&3; return; fi
  local a; read -r -s -p "$1: " a; echo >&2; echo "$a"
}
wait_enter() { [ -t 0 ] && read -r -p "  Press Enter when that is done (or Ctrl+C to stop here)... " _; return 0; }

msg() {   # msg "text"  -> shows a message
  if [ "$UI" = whiptail ]; then whiptail --title "Server Kit" --msgbox "$1" 16 78; else echo "$1" >&2; fi
}

show_file() {   # show_file <path> <title>
  if [ "$UI" = whiptail ]; then whiptail --title "$2" --scrolltext --textbox "$1" $(( $(tput lines 2>/dev/null || echo 24) - 2 )) $(( $(tput cols 2>/dev/null || echo 80) - 2 ))
  else cat "$1"; fi
}

pause() { [ -t 0 ] && read -r -p "Press Enter to go back to the menu..." _; }

# ----------------------------------------------------------------------------------- Nextcloud's occ
OCC_USER=""
occ() {   # occ <args...>  runs Nextcloud's command line tool inside its container
  local c; c=$(NC_CONTAINER) || return 1
  if [ -z "$OCC_USER" ]; then
    # occ must run as the user that owns config.php (www-data on most installs, 1000 on some)
    OCC_USER=$(docker exec "$c" stat -c %u /var/www/html/config/config.php 2>/dev/null || echo www-data)
    [ "$OCC_USER" = 33 ] && OCC_USER=www-data
  fi
  docker exec -u "$OCC_USER" "$c" php occ "$@"
}
add_occ_alias() {
  local c; c=$(NC_CONTAINER) || return 0
  grep -q "alias occ=" /root/.bashrc 2>/dev/null && return 0
  occ status >/dev/null 2>&1 || true
  echo "alias occ='docker exec -u ${OCC_USER:-www-data} $c php occ'" >> /root/.bashrc
  ok "added the 'occ' shortcut (works in new SSH sessions)"
}

run_steps() {
  local s rc
  for s in "$@"; do
    case " ${ALL_STEPS[*]} " in *" $s "*) ;; *) say "Unknown step '$s'. Steps: ${ALL_STEPS[*]}"; continue ;; esac
    "step_$s"; rc=$?
    case $rc in 0) RESULT[$s]="done"; record_module "$s" ;; 2) RESULT[$s]="skipped (needs a manual step first)" ;; *) RESULT[$s]="FAILED (see above / $LOG_FILE)" ;; esac
  done
  head1 "Summary"
  for s in "$@"; do [ -n "${RESULT[$s]:-}" ] && printf '  %-44s %s\n' "${TITLE[$s]}" "${RESULT[$s]}" | tee -a "$LOG_FILE"; done
  echo; say "Full log: $LOG_FILE"
}

# =====================================================================================================
#  STATUS
# =====================================================================================================
status() {
  head1 "Server Kit status ($(hostname), $SERVER_IP)"
  local c
  if have docker; then ok "Docker $(docker --version 2>/dev/null | cut -d, -f1 | awk '{print $3}')"; else bad "Docker not installed"; fi
  if running umbrel; then
    ok "UmbrelOS running ($(docker inspect -f '{{.Config.Image}}' umbrel 2>/dev/null))"
    case "$(umbrel_compose_image)" in *@sha256:*) ok "  pinned: it only changes with  setup.sh update-umbrel" ;;
      *) warn "  not pinned yet: Umbrel may change with the next update (step: pin)" ;; esac
  else bad "UmbrelOS not running"; fi
  if tunnel_connected; then ok "Cloudflare Tunnel connected"; else warn "Cloudflare Tunnel not connected (step: tunnel)"; fi
  HAS_CF && ok "Cloudflare API token saved (Cloudflare steps run by themselves)"
  c=$(find_container 'cloudflared_connector|cloudflared'); [ -n "$c" ] && ok "Cloudflare Tunnel app running ($c)" || warn "Cloudflare Tunnel app not found (install it from the Umbrel App Store)"
  if ! HAS_TEAM; then ok "No team domain set: Nextcloud checks skipped"
  elif c=$(NC_CONTAINER); then
    ok "Nextcloud running ($c)"
    if occ status >/dev/null 2>&1; then
      occ config:system:get trusted_domains 2>/dev/null | grep -qx "$CLOUD_DOMAIN" && ok "  trusted domain $CLOUD_DOMAIN" || warn "  $CLOUD_DOMAIN is not a trusted domain yet (step: nextcloud)"
      [ "$(occ config:system:get overwriteprotocol 2>/dev/null)" = https ] && ok "  overwriteprotocol https" || warn "  overwriteprotocol not set (step: nextcloud)"
      occ app:list 2>/dev/null | grep -qE "^\s*- onlyoffice:" && ok "  ONLYOFFICE connector: $(occ config:app:get onlyoffice DocumentServerUrl 2>/dev/null)" || warn "  ONLYOFFICE connector not installed (step: onlyoffice)"
      occ app:list 2>/dev/null | grep -qE "^\s*- twofactor_totp:" && ok "  two-factor app installed" || warn "  two-factor app not installed (step: twofactor)"
    else warn "  occ does not answer (Nextcloud starting?)"; fi
  else warn "Nextcloud not installed (Umbrel App Store)"; fi
  if HAS_TEAM; then
    if c=$(OO_CONTAINER); then ok "ONLYOFFICE Docs running ($c)"; else warn "ONLYOFFICE Docs not installed (Umbrel App Store)"; fi
    echo "  --- document plugins"; [ -n "$(OO_CONTAINER)" ] && bash "$KIT/euro-office-helpers/install.sh" status 2>&1 | sed 's/^/  | /'
    echo "  --- copy-unlock";      [ -n "$(NC_CONTAINER)" ] && bash "$KIT/euro-office-helpers/copy-unlock.sh" status 2>&1 | sed 's/^/  | /'
  fi
  echo "  --- Umbrel Studio";    running umbrel && bash "$KIT/umbrel-studio/install.sh" status 2>&1 | sed 's/^/  | /'
  echo "  --- from the internet (through Cloudflare)"
  local u code
  local urls=("https://$DASH_DOMAIN/" "https://$DASH_DOMAIN/studio/studio.js" "https://app-check.$DASH_DOMAIN/__studio_router_health")
  HAS_TEAM && urls+=("https://$CLOUD_DOMAIN/status.php" "https://$OFFICE_HOST/healthcheck")
  for u in "${urls[@]}"; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$u" 2>/dev/null || echo 000)
    [ "$code" = 200 ] && ok "$u ($code)" || warn "$u answered $code"
  done
}

# =====================================================================================================
#  REMOVE (add-ons only; Umbrel, Nextcloud and their data are never deleted by this kit)
# =====================================================================================================
remove_menu() {
  local pick s
  pick=$(checklist "Remove add-ons" "Tick what to REMOVE. Your files, Nextcloud and Umbrel are not touched." \
    studio "Umbrel Studio (your Studio settings and images are kept)" off \
    plugins "Document plugins (auto-sync, fit images)" off \
    copyunlock "Copy-unlock (copying blocked again on locked shares)" off)
  [ -n "$pick" ] || return 0
  yesno "Remove: $pick ?" || return 0
  for s in $pick; do
    case $s in
      studio)     bash "$KIT/umbrel-studio/install.sh" uninstall 2>&1 | sed 's/^/  | /' ;;
      plugins)    bash "$KIT/euro-office-helpers/install.sh" autorepair off 2>&1 | sed 's/^/  | /'
                  bash "$KIT/euro-office-helpers/install.sh" uninstall 2>&1 | sed 's/^/  | /' ;;
      copyunlock) bash "$KIT/euro-office-helpers/copy-unlock.sh" autorepair off 2>&1 | sed 's/^/  | /'
                  bash "$KIT/euro-office-helpers/copy-unlock.sh" undo 2>&1 | sed 's/^/  | /' ;;
    esac
  done
}

# =====================================================================================================
#  THE MANUAL STEPS (things no script can do: Contabo, Cloudflare, Umbrel's App Store)
# =====================================================================================================
checklist_text() {
local T=""; HAS_TEAM && T=1
cat <<EOF
THINGS YOU DO BY HAND   server $SERVER_IP | dashboard $DASH_DOMAIN${T:+ | team $CLOUD_DOMAIN}
Full explanations: GUIDE-simple.md.  Cloudflare values, filled in: $KIT/cloudflare-ready/

BEFORE THE INSTALLER
 [ ] Contabo panel > your VPS > Reinstall > Ubuntu 24.04 (plain). Set a new root password.
 [ ] Contabo panel > Network Services > Firewall: one inbound rule TCP 22 from any. Assign to the VPS.
 [ ] Laptop:  ssh-keygen -R $SERVER_IP     then    ssh root@$SERVER_IP
 [ ] Copy the kit up:  scp server-kit.zip root@$SERVER_IP:/root/
     On the server:    cd /root && python3 -m zipfile -e server-kit.zip . && bash server-kit/setup.sh
     Answer the setup questions, then tick: Update Ubuntu + Docker, UmbrelOS.  'reboot' if it asks.

UMBREL (open with: ssh -L 8080:localhost:80 root@$SERVER_IP  ->  http://localhost:8080)
 [ ] Create your Umbrel account (strong password, not the root one).
 [ ] App Store: install  Cloudflare Tunnel${T:+,  Nextcloud (note the admin login it shows),  ONLYOFFICE Docs}.

CLOUDFLARE (dash.cloudflare.com)  - the domain(s) must already be in your Cloudflare account
 [ ] DNS: delete old A/AAAA/CNAME records pointing at a server or old tunnel (keep MX/TXT: email).
 [ ] Networking > Tunnels > Create tunnel (Cloudflared), name '$TUNNEL_NAME'. Copy the install command (secret).
     Umbrel > Cloudflare Tunnel app > Settings > paste into Connector token > Save & Restart. Status: Healthy.
 [ ] Tunnel routes:            cloudflare-ready/1-tunnel-routes.txt
EOF
[ -n "$T" ] && echo " [ ] Office lock-down rule:    cloudflare-ready/2-office-lockdown.txt"
cat <<EOF
 [ ] Speed rules (optional):   cloudflare-ready/3-speed-rules.txt
 [ ] Edge Worker (optional):   cloudflare-ready/4-edge-worker.txt

THEN THE INSTALLER AGAIN  (bash $KIT/setup.sh)
 [ ] Tick: ${T:+Nextcloud settings, ONLYOFFICE, two-factor, document plugins, copy-unlock, }Umbrel Studio.

FINISH
EOF
[ -n "$T" ] && echo " [ ] Nextcloud https://$CLOUD_DOMAIN : change admin password, add team accounts, upload files."
cat <<EOF
 [ ] Two-factor: Umbrel Settings > Two-factor authentication${T:+; Nextcloud Personal settings > Security > TOTP}.
 [ ] Studio: Settings > Umbrel Studio > Backup > Load backup (if you have a Studio backup file).
 [ ] Check: bash $KIT/setup.sh status
EOF
}

# Ready-to-paste Cloudflare settings with this server's values (rewritten on every settings save)
render_cloudflare() {
  local d="$KIT/cloudflare-ready"
  mkdir -p "$d" 2>/dev/null || return 0
  rm -f "${d:?}/1-tunnel-routes.txt" "${d:?}/2-office-lockdown.txt" "${d:?}/3-speed-rules.txt" "${d:?}/4-edge-worker.txt"
  {
    echo "CLOUDFLARE TUNNEL ROUTES   (tunnel: $TUNNEL_NAME, server: $SERVER_IP)"
    echo "Cloudflare > Networking > Tunnels > $TUNNEL_NAME > Public hostnames (or Routes > Add route > Published application)."
    echo "Service type HTTP for all. Order matters: the /studio/ route must be ABOVE the plain $DASH_DOMAIN route,"
    echo "and the * route (app addresses) goes LAST. Cloudflare makes the DNS record and certificate for it."
    echo
    printf '  %-3s %-32s %-12s %s\n' "#" "Hostname (subdomain + domain)" "Path" "Service URL"
    printf '  %-3s %-32s %-12s %s\n' 1 "$DASH_DOMAIN" '^/studio/' "http://$SERVER_IP:$STUDIO_PORT   (Umbrel Studio)"
    printf '  %-3s %-32s %-12s %s\n' 2 "$DASH_DOMAIN" "(empty)" "http://$SERVER_IP:$ROUTER_PORT   (Umbrel dashboard, via the app router so apps can open inside it; :80 also works, without that)"
    local n=3
    if HAS_TEAM; then
      printf '  %-3s %-32s %-12s %s\n' 3 "$CLOUD_DOMAIN" "(empty)" "http://$SERVER_IP:$NC_PORT   (Nextcloud)"
      printf '  %-3s %-32s %-12s %s\n' 4 "$OFFICE_HOST" "(empty)" "http://$SERVER_IP:$OO_PORT   (ONLYOFFICE Docs)"
      n=5
    fi
    printf '  %-3s %-32s %-12s %s\n' "$n" "*.$DASH_DOMAIN" "(empty)" "http://$SERVER_IP:$ROUTER_PORT   (app addresses, e.g. immich.$DASH_DOMAIN)"
  } > "$d/1-tunnel-routes.txt"
  if HAS_TEAM; then
    cat > "$d/2-office-lockdown.txt" <<EOF
OFFICE LOCK-DOWN RULE
Cloudflare > $CLOUD_DOMAIN > Security > WAF > Custom rules > Create rule
  Name:   office-lockdown
  Action: Block
  Expression (click "Edit expression", paste this one line):

(http.host eq "$OFFICE_HOST" and (starts_with(http.request.uri.path, "/converter") or starts_with(http.request.uri.path, "/ConvertService.ashx") or starts_with(http.request.uri.path, "/coauthoring/CommandService.ashx") or starts_with(http.request.uri.path, "/command") or starts_with(http.request.uri.path, "/docbuilder")))

Why: Umbrel's ONLYOFFICE Docs runs without its security key, so these back-office addresses must not be
reachable from the internet. Nextcloud uses them internally, so blocking them breaks nothing.
EOF
  fi
  cat > "$d/3-speed-rules.txt" <<EOF
SPEED RULES FOR $DASH_DOMAIN  (optional; explanations in cloudflare/cache-rules.md)

1) Cloudflare > $DASH_DOMAIN > Caching > Cache Rules > Create rule  (five rules, in this order)
   Every rule starts with http.host eq "$DASH_DOMAIN", so the app addresses (*.$DASH_DOMAIN) are never touched.
   a) studio-api-no-cache    expression: (http.host eq "$DASH_DOMAIN" and starts_with(http.request.uri.path, "/studio/api/"))
                             Cache eligibility: Bypass cache
   b) studio-media           expression: (http.host eq "$DASH_DOMAIN" and starts_with(http.request.uri.path, "/studio/media/"))
                             Eligible for cache; Edge TTL: use cache-control header if present
   c) studio-code            expression: (http.host eq "$DASH_DOMAIN" and http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"})
                             Eligible for cache; Edge TTL: ignore cache-control header, 30 days
   d) umbrel-locales-fonts   expression: (http.host eq "$DASH_DOMAIN" and (starts_with(http.request.uri.path, "/locales/") or starts_with(http.request.uri.path, "/fonts/")))
                             Eligible for cache; Edge TTL: ignore cache-control header, 1 day
   e) umbrel-code-files      expression: (http.host eq "$DASH_DOMAIN" and starts_with(http.request.uri.path, "/assets/") and (ends_with(http.request.uri.path, ".js") or ends_with(http.request.uri.path, ".css")))
                             Eligible for cache; Edge TTL: ignore cache-control header, 1 year; Browser TTL: override, 1 year
                             (Umbrel's code files get a new name with every version, so keeping them is safe)

2) Cloudflare > $DASH_DOMAIN > Rules > Transform Rules > Modify Response Header > Create
   Name: browser-revalidate
   Expression: (http.host eq "$DASH_DOMAIN" and (http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"} or starts_with(http.request.uri.path, "/locales/") or starts_with(http.request.uri.path, "/fonts/")))
   Set static:  Cache-Control  =  max-age=60, stale-while-revalidate=604800
   Then a second one, BELOW it:  Name: studio-versioned-immutable
   Expression: (http.host eq "$DASH_DOMAIN" and http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"} and http.request.uri.query contains "v=")
   Set static:  Cache-Control  =  public, max-age=31536000, immutable

2b) Same place, but Modify Request URL (Rewrite URL) > Create   (lets installed apps find their name and icons)
   Name: app-details-manifest
   Expression: (http.host eq "$DASH_DOMAIN" and http.request.uri.path eq "/site.webmanifest")
   Path > Rewrite to > Static:  /studio/manifest.webmanifest

${CLOUD_DOMAIN:+1b) Cloudflare > $CLOUD_DOMAIN > Caching > Cache Rules > Create rule  (two rules)
   a) nextcloud-theme-files  expression: (http.host eq "$CLOUD_DOMAIN" and starts_with(http.request.uri.path, "/apps/theming/") and http.request.uri.query contains "v=")
                             Eligible for cache; Edge TTL: ignore cache-control header, 30 days; Browser TTL: override, 7 days
   b) office-program-files   expression: (http.host eq "$OFFICE_HOST" and (starts_with(http.request.uri.path, "/fonts/") or http.request.uri.path contains "/web-apps/" or http.request.uri.path contains "/sdkjs/" or http.request.uri.path contains "/sdkjs-plugins/" or http.request.uri.path contains "/dictionaries/") and not starts_with(http.request.uri.path, "/cache/"))
                             Eligible for cache; Edge TTL: use cache-control header if present
}
3) On $DASH_DOMAIN${CLOUD_DOMAIN:+ and $CLOUD_DOMAIN}:
   Caching > Tiered Cache: Smart Tiered Caching ON
   Caching > Configuration > Browser Cache TTL: Respect Existing Headers
   Speed > Optimization > Protocol Optimization: 0-RTT Connection Resumption ON, Early Hints ON
   Scrape Shield > Email Address Obfuscation: OFF
   SSL/TLS > Edge Certificates > Minimum TLS Version: TLS 1.2
   (Not Argo Smart Routing: it costs money.)

Nothing needs purging after a Studio update: Studio's files load with their version in the address.
(With a Cloudflare API token saved, all of this is done by:  setup.sh install speed)
EOF
  local edge_note=""
  [ "$EDGE_WORKER" = no ] && edge_note="TURNED OFF in the settings (EDGE_WORKER=no): skip this."
  cat > "$d/4-edge-worker.txt" <<EOF
EDGE WORKER FOR $DASH_DOMAIN  (optional, free; the code is lib/edge-worker.js, explained at its top)
It answers the dashboard page and the App Store list from the Cloudflare server nearest you
(Karachi from Pakistan) instead of this server.
$edge_note

1) Workers & Pages > KV > Create: name  server-kit-edge
2) Workers & Pages > Create > Worker > name  server-kit-edge > Deploy, then Edit code:
   replace everything with the contents of  $KIT/lib/edge-worker.js  > Deploy
3) The Worker > Settings > Bindings:
     KV namespace         EDGE_KV               = server-kit-edge
EOF
  if [ "$ORIGIN_MODE" = direct ]; then cat > "$d/5-direct.txt" <<EOF
DIRECT CONNECTION (ORIGIN_MODE=direct): Cloudflare connects to this server itself, without the tunnel hop.
(The tunnel stays installed: pointing the DNS records back at it, as in 1-tunnel-routes.txt, undoes this.)

1) On the server:  bash $KIT/lib/cf-firewall.sh apply      (only Cloudflare may use the ports below)
2) Contabo panel > Network Services > Firewall: add an inbound TCP rule for ports
   $STUDIO_PORT, $ROUTER_PORT, $NC_PORT, $OO_PORT from any source (keep the SSH rule).
3) Cloudflare, zone $DASH_DOMAIN${CLOUD_DOMAIN:+ and zone $CLOUD_DOMAIN}: SSL/TLS > Overview > Flexible;
   SSL/TLS > Edge Certificates > Always Use HTTPS: on.
4) Rules > Origin Rules > Create (zone $DASH_DOMAIN), "Destination Port > Rewrite to":
     direct-studio     (http.host eq "$DASH_DOMAIN" and starts_with(http.request.uri.path, "/studio/"))      $STUDIO_PORT
     direct-dashboard  (http.host eq "$DASH_DOMAIN" and not starts_with(http.request.uri.path, "/studio/"))  $ROUTER_PORT
     direct-apps       (ends_with(http.host, ".$DASH_DOMAIN"))                                               $ROUTER_PORT
EOF
    [ -n "$CLOUD_DOMAIN" ] && cat >> "$d/5-direct.txt" <<EOF
   and in zone $CLOUD_DOMAIN:
     direct-nextcloud  (http.host eq "$CLOUD_DOMAIN")                                                     $NC_PORT
     direct-office     (http.host eq "$OFFICE_HOST")                                                       $OO_PORT
EOF
    cat >> "$d/5-direct.txt" <<EOF
5) DNS: change $DASH_DOMAIN, *.$DASH_DOMAIN${CLOUD_DOMAIN:+, $CLOUD_DOMAIN, $OFFICE_HOST} from the tunnel
   CNAME to an A record: $SERVER_IP, proxied (orange cloud).
(With a Cloudflare API token saved, steps 3-5 are done by:  setup.sh install speed)
EOF
  else
    rm -f "$d/5-direct.txt"
  fi
  {
    echo "4) The Worker > Settings > Domains & Routes > Add > Route (zone $DASH_DOMAIN), one for each:"
    printf '     %s\n' "$DASH_DOMAIN/" "$DASH_DOMAIN/app-store*" "$DASH_DOMAIN/community-app-store*" "$DASH_DOMAIN/settings*" \
      "$DASH_DOMAIN/files*" "$DASH_DOMAIN/login*" "$DASH_DOMAIN/onboarding*" "$DASH_DOMAIN/edit-widgets*" \
      "$DASH_DOMAIN/trpc/appStore.registry*" "$DASH_DOMAIN/trpc/user.logout*" "$DASH_DOMAIN/__edge/*"
    echo "   (Do NOT add $DASH_DOMAIN/* : the dashboard's once-a-second status calls would use up the free plan.)"
    echo
    echo "Check: https://$DASH_DOMAIN/__edge/version answers with a version number."
    echo "(With a Cloudflare API token saved, all of this is done by:  setup.sh install speed)"
  } >> "$d/4-edge-worker.txt"
}

show_cloudflare() {
  [ -f "$KIT/cloudflare-ready/1-tunnel-routes.txt" ] || render_cloudflare
  local f; f=$(mktemp) || return 0
  cat "$KIT/cloudflare-ready/"*.txt > "$f" 2>/dev/null
  show_file "$f" "Cloudflare settings, filled in ($KIT/cloudflare-ready/)"
  rm -f "${f:?}"
}

valid_ip()   { [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; }
valid_host() { [[ "$1" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,}$ ]]; }
valid_port() { [[ "$1" =~ ^[0-9]{2,5}$ ]] && [ "$1" -le 65535 ]; }
valid_name() { [[ "$1" =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]]; }
ask_valid() {   # ask_valid "question" "default" <validator> [empty-ok]  -> prints the checked answer
  local a
  while true; do
    a=$(ask "$1" "$2") || return 1
    a=$(printf '%s' "$a" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
    if [ -z "$a" ] && [ "${4:-}" = empty-ok ]; then echo ""; return 0; fi
    "$3" "$a" && { echo "$a"; return 0; }
    msg "\"$a\" does not look right. Please try again."
  done
}

# Asks for everything that differs between servers, checks each answer, shows a summary, saves.
settings_wizard() {
  local ip dd cd oh tn np op sp od
  msg "Server settings

These are the things that change from one server to another.
Each question shows the current value: press Enter to keep it, or type a new one.

If this server only runs the Umbrel dashboard (no team Nextcloud), type - for the team domain."
  ip=$(ask_valid "Server IP address (shown in the Contabo panel)" "$SERVER_IP" valid_ip) || return 1
  dd=$(ask_valid "Domain for your personal Umbrel dashboard" "$DASH_DOMAIN" valid_host) || return 1
  cd=$(ask_valid "Domain for the team Nextcloud (type - for none)" "${CLOUD_DOMAIN:--}" valid_host_or_none) || return 1
  [ "$cd" = "-" ] && cd=""
  oh=""
  if [ -n "$cd" ]; then
    od="$OFFICE_HOST"; case "$od" in *".$cd") ;; *) od="office.$cd" ;; esac
    oh=$(ask_valid "Address for the document editor (usually office.$cd)" "$od" valid_host) || return 1
  fi
  tn="$TUNNEL_NAME"; np="$NC_PORT"; op="$OO_PORT"; sp="$STUDIO_PORT"; rp="$ROUTER_PORT"
  local ew="$EDGE_WORKER" om="$ORIGIN_MODE"
  if yesno "Change the advanced settings too (tunnel name, app ports, Cloudflare options)?

Choose No unless you know they are different on this server.
Now: tunnel $tn, Nextcloud port $np, ONLYOFFICE port $op, Studio port $sp, app router port $rp."; then
    tn=$(ask_valid "Cloudflare tunnel name" "$tn" valid_name) || return 1
    if [ -n "$cd" ]; then
      np=$(ask_valid "Nextcloud's port (the number in the app's address in Umbrel)" "$np" valid_port) || return 1
      op=$(ask_valid "ONLYOFFICE Docs' port" "$op" valid_port) || return 1
    fi
    sp=$(ask_valid "Port for the Umbrel Studio service (any free port)" "$sp" valid_port) || return 1
    rp=$(ask_valid "Port for the app router (any free port)" "$rp" valid_port) || return 1
    if yesno "Let Cloudflare answer the dashboard page and the App Store list from its server nearest you?
(The edge Worker: faster first visits and app starts. Free. Logins are still checked by this server.)"; then ew=yes; else ew=no; fi
    if yesno "Let Cloudflare connect to this server directly instead of through the tunnel?
(Faster and steadier from Pakistan: no tunnel hop. Needs four ports opened in the Contabo firewall;
the installer lets only Cloudflare use them. The tunnel stays installed as the fallback.)"; then om=direct; else om=tunnel; fi
  fi
  local team_lines="  Team Nextcloud:   (none on this server)"
  [ -n "$cd" ] && team_lines="  Team Nextcloud:   $cd   (port $np)
  Document editor:  $oh   (port $op)"
  YESNO_H=18 yesno "Save these settings?

  Server IP:        $ip
  Dashboard:        $dd
$team_lines
  Tunnel name:      $tn
  Studio port:      $sp   (app router $rp)" || { msg "Nothing was saved."; return 1; }
  SERVER_IP="$ip"; DASH_DOMAIN="$dd"; CLOUD_DOMAIN="$cd"; OFFICE_HOST="$oh"
  TUNNEL_NAME="$tn"; NC_PORT="$np"; OO_PORT="$op"; STUDIO_PORT="$sp"; ROUTER_PORT="$rp"
  EDGE_WORKER="$ew"; ORIGIN_MODE="$om"
  save_conf
  say "Saved to $CONF_FILE. Cloudflare settings with these values: $KIT/cloudflare-ready/"
  msg "Saved.

The Cloudflare settings, filled in with these values, are in
  $KIT/cloudflare-ready/
and in the menu under 'Show the Cloudflare settings'."
}
valid_host_or_none() { [ "$1" = "-" ] || valid_host "$1"; }

# ---- kit 2.27: the same settings without questions, for the Setup wizard (lib/wizard.py)
detect_ip() { curl -fsS -m 5 https://api.ipify.org 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}'; }
settings_json() {   # what the wizard shows: current settings (or the defaults), the server's own IP, what is saved
  local ip; ip=$(detect_ip)
  python3 - "$SERVER_IP" "$DASH_DOMAIN" "$CLOUD_DOMAIN" "$OFFICE_HOST" "$TUNNEL_NAME" "$NC_PORT" "$OO_PORT" "$STUDIO_PORT" \
    "$ROUTER_PORT" "$EDGE_WORKER" "$ORIGIN_MODE" "$ip" "$([ -f "$CONF_FILE" ] && echo 1)" "$(HAS_CF && echo 1)" "$(kit_ver)" <<'PY'
import json, sys
a = sys.argv[1:]
keys = ["SERVER_IP", "DASH_DOMAIN", "CLOUD_DOMAIN", "OFFICE_HOST", "TUNNEL_NAME", "NC_PORT", "OO_PORT", "STUDIO_PORT",
        "ROUTER_PORT", "EDGE_WORKER", "ORIGIN_MODE"]
print(json.dumps({"settings": dict(zip(keys, a[:11])), "detected_ip": a[11], "saved": a[12] == "1",
                  "cloudflare_token": a[13] == "1", "kit": a[14]}))
PY
}
settings_set() {   # settings_set KEY=value ... : each value checked like the questions check it; saved only if all are fine
  local kv k v bad=""
  for kv in "$@"; do
    k="${kv%%=*}"; v=$(printf '%s' "${kv#*=}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
    case "$k" in
      SERVER_IP)   valid_ip "$v" || bad="$bad $k"; SERVER_IP="$v" ;;
      DASH_DOMAIN) valid_host "$v" || bad="$bad $k"; DASH_DOMAIN="$v" ;;
      CLOUD_DOMAIN) [ "$v" = "-" ] && v=""; [ -z "$v" ] || valid_host "$v" || bad="$bad $k"; CLOUD_DOMAIN="$v" ;;
      OFFICE_HOST) [ -z "$v" ] || valid_host "$v" || bad="$bad $k"; OFFICE_HOST="$v" ;;
      TUNNEL_NAME) valid_name "$v" || bad="$bad $k"; TUNNEL_NAME="$v" ;;
      NC_PORT|OO_PORT|STUDIO_PORT|ROUTER_PORT) valid_port "$v" || bad="$bad $k"; printf -v "$k" '%s' "$v" ;;
      EDGE_WORKER) case "$v" in yes|no) EDGE_WORKER="$v" ;; *) bad="$bad $k" ;; esac ;;
      ORIGIN_MODE) case "$v" in tunnel|direct) ORIGIN_MODE="$v" ;; *) bad="$bad $k" ;; esac ;;
      *) bad="$bad $k" ;;
    esac
  done
  if [ -n "$CLOUD_DOMAIN" ]; then case "$OFFICE_HOST" in *".$CLOUD_DOMAIN") ;; *) OFFICE_HOST="office.$CLOUD_DOMAIN" ;; esac
  else OFFICE_HOST=""; fi
  [ -z "$bad" ] || { echo "BAD$bad"; return 1; }
  save_conf >/dev/null 2>&1; echo "SAVED"
}
cloudflare_token_set() {   # the token on stdin: checked with Cloudflare, then kept for the Cloudflare steps (root only)
  local t; t=$(tr -d '[:space:]')
  [ -n "$t" ] || { echo "BAD empty"; return 1; }
  if CF_API_TOKEN="$t" python3 "$KIT/lib/cloudflare.py" check --conf "$CONF_FILE" >/dev/null 2>&1; then
    mkdir -p "$SECRET_DIR" && chmod 700 "$SECRET_DIR"
    ( umask 077; printf '%s' "$t" > "$CF_TOKEN_FILE" ); echo "SAVED"
  else
    echo "BAD rejected"; return 1
  fi
}

install_menu() {
  local pick id items=()
  for id in "${ALL_STEPS[@]}"; do
    if ! HAS_TEAM && [[ "$id" =~ ^(nextcloud|onlyoffice|twofactor|plugins|copyunlock)$ ]]; then continue; fi
    items+=("$id" "[${STEP_INSTALLER[$id]}] ${TITLE[$id]}" off)
  done
  local hint="Type the numbers of what you want, separated by spaces."
  [ "$UI" = whiptail ] && hint="Tick with SPACE, confirm with ENTER."
  pick=$(checklist "Install or update" "$hint Safe to repeat anything. [1] = installer 1, [2] = installer 2.
Server $SERVER_IP | dashboard $DASH_DOMAIN${CLOUD_DOMAIN:+ | team $CLOUD_DOMAIN}" \
    "${items[@]}")
  [ -n "${pick// /}" ] || return 0
  # shellcheck disable=SC2086
  run_steps $pick
}

main_menu() {
  local choice
  while true; do
    choice=$(menu "Server Kit $KIT_VERSION" "Server $SERVER_IP  |  $DASH_DOMAIN${CLOUD_DOMAIN:+  |  $CLOUD_DOMAIN}" \
      inst1      "Installer 1: UmbrelOS + Nextcloud + ONLYOFFICE" \
      inst2      "Installer 2: all our changes (Studio, speed, plugins...)" \
      install    "Install or update single steps (tick boxes)" \
      status     "Check what is installed and working" \
      manual     "Show the steps you do by hand (Contabo, Cloudflare, Umbrel)" \
      cloudflare "Show the Cloudflare settings, filled in" \
      remove     "Remove an add-on" \
      settings   "Change server IP, domains, ports" \
      quit       "Quit") || break
    case "$choice" in
      inst1)    installer_run 1; pause ;;
      inst2)    installer_run 2; pause ;;
      install)  install_menu; pause ;;
      status)   status; pause ;;
      manual)   checklist_text > /tmp/server-kit-checklist.txt; show_file /tmp/server-kit-checklist.txt "Steps by hand"; [ "$UI" = whiptail ] || pause ;;
      cloudflare) show_cloudflare; [ "$UI" = whiptail ] || pause ;;
      remove)   remove_menu; pause ;;
      settings) settings_wizard ;;
      quit|"")  break ;;
    esac
  done
}

load_steps

# ----------------------------------------------------------------------------------- the two installers
installer_intro() {
  if [ "$1" = 1 ]; then
    msg "Installer 1 of 2: UmbrelOS + Nextcloud + ONLYOFFICE

This sets up a fresh Ubuntu server: updates, Docker, UmbrelOS (the exact
tested version, pinned), your Umbrel account, the Umbrel apps
($(wanted_apps)), the Cloudflare tunnel, and Nextcloud + ONLYOFFICE
in working order.

You need: the server's IP, your domains already added to Cloudflare, and
(optional, saves most of the clicking) a Cloudflare API token.
It takes 20-40 minutes. Every step can be run again safely.
When it is done, run installer 2 for all the customisations."
  else
    msg "Installer 2 of 2: all our changes

This adds everything made on top of UmbrelOS: Umbrel Studio (looks,
icon packs, layout), the app router (an address per app, apps opening
inside the dashboard), the saved copy for instant start, your Studio
settings and pictures, the document plugins, copy-unlock, and the
Cloudflare speed rules.

Run it after installer 1 (or on a server that already has UmbrelOS).
It takes about 5 minutes. Every step can be run again safely."
  fi
}
installer_run() {   # installer_run 1|2
  local n="$1"
  [ -t 0 ] && installer_intro "$n"
  if [ ! -f "$CONF_FILE" ] || [ -t 0 ]; then
    settings_wizard || { echo "Settings not saved; nothing installed."; return 1; }
  fi
  [ -t 0 ] && cloudflare_token_question
  if [ "$n" = 1 ]; then run_steps "${BASE_STEPS[@]}"; say "Next: bash $KIT/2-install-custom.sh"
  else run_steps "${CUSTOM_STEPS[@]}"; say "Done. Open https://$DASH_DOMAIN and press Ctrl+F5."; fi
}
cloudflare_token_question() {
  mkdir -p "$SECRET_DIR" && chmod 700 "$SECRET_DIR"
  if HAS_CF; then
    yesno "A Cloudflare API token is saved on this server. Use it for the Cloudflare steps?" && return 0
    rm -f "$CF_TOKEN_FILE"
  fi
  local t
  t=$(ask_secret "Cloudflare API token (optional: press Enter to skip and do the Cloudflare part by hand).
How to make one: GUIDE-simple.md, 'Cloudflare API token'.") || return 0
  t=$(printf '%s' "$t" | tr -d '[:space:]')
  [ -n "$t" ] || { say "  no Cloudflare token: the Cloudflare parts will be shown as steps to do by hand"; return 0; }
  if CF_API_TOKEN="$t" python3 "$KIT/lib/cloudflare.py" check --conf "$CONF_FILE"; then
    if yesno "Keep the token on this server for later runs? (only root can read it; it is never put in any download)"; then
      ( umask 077; printf '%s' "$t" > "$CF_TOKEN_FILE" ); ok "token saved in $CF_TOKEN_FILE"
    fi
    export CF_API_TOKEN="$t"
  else
    warn "that token did not work (message above): the Cloudflare parts will be shown as steps to do by hand"
  fi
}
list_steps() {
  local id
  printf '%-4s %-12s %s\n' "Inst" "Step" "What it does (file)"
  for id in "${ALL_STEPS[@]}"; do printf '%-4s %-12s %s  (%s)\n' "${STEP_INSTALLER[$id]}" "$id" "${TITLE[$id]}" "${STEP_FILE[$id]#"$KIT"/}"; done
}

# ----------------------------------------------------------------------------------- entry point
# tests (rtest/test_modules.sh) source this file for its functions only
[ "${SERVER_KIT_SOURCE:-}" = 1 ] && return 0

if [ ! -f "$CONF_FILE" ]; then
  if [ "${1:-}" = installer ] || [ "${2:-}" = --json ] || [[ "${1:-}" =~ ^(settings-json|settings-set|cloudflare-token-set|wizard)$ ]]; then :
  elif [ $# -eq 0 ] || [ "${1:-}" = settings ]; then
    say "First run on this server: a few questions about it."
    settings_wizard || { echo "Settings not saved. Run  bash $KIT/setup.sh  again when ready."; exit 1; }
    [ "${1:-}" = settings ] && exit 0
  else
    say "NOTE: no settings saved yet; using $SERVER_IP / $DASH_DOMAIN / ${CLOUD_DOMAIN:-no team domain}. Run: bash $KIT/setup.sh settings"
  fi
fi
case "${1:-menu}" in
  menu)      main_menu ;;
  status)    status ;;
  settings)  settings_wizard ;;
  cloudflare) [ -f "$KIT/cloudflare-ready/1-tunnel-routes.txt" ] || render_cloudflare; cat "$KIT/cloudflare-ready/"*.txt ;;
  checklist) checklist_text ;;
  install)   shift; [ $# -gt 0 ] || { echo "Which steps? ${ALL_STEPS[*]}"; exit 1; }; run_steps "$@" ;;
  installer) installer_run "${2:-}" ;;
  steps)     list_steps ;;
  modules)   list_modules "${2:-}" ;;
  cloudflare-token) cloudflare_token_question ;;
  settings-json) settings_json ;;
  settings-set)  shift; settings_set "$@" ;;
  cloudflare-token-set) cloudflare_token_set ;;
  wizard)    shift; exec python3 "$KIT/lib/wizard.py" "$@" ;;
  autocache) shift; if HAS_CF; then cf autocache "$@"; else echo "No Cloudflare API token saved: bash $0 cloudflare-token"; fi ;;
  update-umbrel) update_umbrel ;;
  report)    python3 "$KIT/lib/maintenance.py" report --text ;;
  versions)  python3 "$KIT/lib/maintenance.py" state | python3 -c 'import json,sys; [print(s["id"], s["made"], "|", s["label"], "| UmbrelOS", s.get("umbrel_version"), "| Studio", s.get("studio"), "| kept" if s.get("keep") else "") for s in json.load(sys.stdin)["snapshots"]]' ;;
  save-version) SERVER_KIT_NO_SYSTEMD=1 python3 "$KIT/lib/maintenance.py" run-job "job-$(date +%Y%m%d-%H%M%S)" snapshot "${2:-Saved from the command line}"; echo "Saved. List: bash $0 versions" ;;
  go-back)   [ -n "${2:-}" ] || { echo "Which version? bash $0 versions"; exit 1; }
             j="job-$(date +%Y%m%d-%H%M%S)"; SERVER_KIT_NO_SYSTEMD=1 python3 "$KIT/lib/maintenance.py" run-job "$j" restore "$2"
             cat "/var/lib/server-kit/jobs/$j/log.txt" 2>/dev/null ;;
  *)         echo "Usage: bash $0 [status | settings | cloudflare | cloudflare-token | autocache [--dry-run] | checklist | steps | install <step>... | installer 1|2 | modules [--json] | update-umbrel | report | versions | save-version [name] | go-back <id>]"; exit 1 ;;
esac
