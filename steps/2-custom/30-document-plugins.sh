# shellcheck shell=bash
# Installer 2, step "plugins": Document plugins (auto-sync, fit images)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step plugins 2 60 "Document plugins (auto-sync, fit images)"
module_info plugins group=team apps="onlyoffice-nextcloud" conf="CLOUD_DOMAIN" needs="onlyoffice" desc="Document plugins: auto-sync and fit images"

check_plugins() { HAS_TEAM && bash "$(kept_kit)/euro-office-helpers/install.sh" status 2>/dev/null | grep -q "RESULT *: OK" && echo installed || echo absent; }

step_plugins() {
  head1 "${TITLE[plugins]}"
  HAS_TEAM || { no_team; return 2; }
  OO_CONTAINER >/dev/null || { warn "ONLYOFFICE Docs is not installed yet: install it from the Umbrel App Store first"; return 2; }
  bash "$KIT/euro-office-helpers/install.sh" install 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  [ "${PIPESTATUS[0]}" = 0 ] || { bad "the plugin installer stopped (messages above)"; return 1; }
  # the 10-minute repair runs the kept copy in /opt/server-kit (kit installs keep it current; the unpacked kit may be deleted)
  bash "$(kept_kit)/euro-office-helpers/install.sh" autorepair on 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  ok "plugins installed; they put themselves back after ONLYOFFICE updates"
  return 0
}
