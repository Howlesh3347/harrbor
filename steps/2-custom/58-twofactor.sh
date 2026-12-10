# shellcheck shell=bash
# Installer 2 (team office module), step "twofactor": Two-factor login app for Nextcloud
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step twofactor 2 58 "Two-factor login app for Nextcloud"
module_info twofactor group=team apps="nextcloud" conf="CLOUD_DOMAIN" needs="nextcloud" desc="Two-factor login for Nextcloud"

check_twofactor() { HAS_TEAM && NC_CONTAINER >/dev/null 2>&1 && occ app:list 2>/dev/null | grep -qE "^\s*- twofactor_totp:" && echo installed || echo absent; }

step_twofactor() {
  head1 "${TITLE[twofactor]}"
  HAS_TEAM || { no_team; return 2; }
  NC_CONTAINER >/dev/null || { warn "Nextcloud is not installed yet"; return 2; }
  occ status >/dev/null 2>&1 || { bad "Nextcloud does not answer yet"; return 1; }
  if occ app:list 2>/dev/null | grep -qE "^\s*- twofactor_totp:"; then occ app:enable twofactor_totp >/dev/null 2>&1; ok "two-factor app already installed"
  else occ app:install twofactor_totp >>"$LOG_FILE" 2>&1 && ok "installed the two-factor (TOTP) app" || { bad "could not install twofactor_totp"; return 1; }; fi
  say "  Each person then scans a QR code: Nextcloud > Personal settings > Security > TOTP."
  return 0
}
