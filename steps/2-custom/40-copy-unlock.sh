# shellcheck shell=bash
# Installer 2, step "copyunlock": Copy allowed, downloads locked
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step copyunlock 2 62 "Copy allowed, downloads locked"
module_info copyunlock group=team apps="nextcloud" conf="CLOUD_DOMAIN" needs="onlyoffice" desc="Copying allowed in documents, downloads stay locked"

check_copyunlock() { HAS_TEAM && bash "$(kept_kit)/euro-office-helpers/copy-unlock.sh" status 2>/dev/null | grep -q "copying is ON" && echo installed || echo absent; }

step_copyunlock() {
  head1 "${TITLE[copyunlock]}"
  HAS_TEAM || { no_team; return 2; }
  NC_CONTAINER >/dev/null || { warn "Nextcloud is not installed yet"; return 2; }
  bash "$KIT/euro-office-helpers/copy-unlock.sh" 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  [ "${PIPESTATUS[0]}" = 0 ] || { bad "copy-unlock stopped (messages above). Is the ONLYOFFICE app installed in Nextcloud?"; return 1; }
  # the 10-minute repair runs the kept copy in /opt/server-kit (kit installs keep it current; the unpacked kit may be deleted)
  bash "$(kept_kit)/euro-office-helpers/copy-unlock.sh" autorepair on 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  ok "copying allowed; it re-applies itself after Nextcloud app updates"
  return 0
}
