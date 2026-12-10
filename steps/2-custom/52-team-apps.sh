# shellcheck shell=bash
# Installer 2, step "teamapps": the team office apps (Nextcloud, ONLYOFFICE Docs) from Umbrel's App Store
# (kit 2.19: moved out of installer 1; optional, needs the team domain)
register_step teamapps 2 52 "Team office apps (Nextcloud, ONLYOFFICE Docs)"
module_info teamapps group=team conf="CLOUD_DOMAIN" needs="apps" desc="Nextcloud and ONLYOFFICE Docs for your team, on your team domain"

check_teamapps() { local a; for a in $(team_apps); do app_running "$a" || { echo absent; return; }; done; echo installed; }

step_teamapps() {
  head1 "${TITLE[teamapps]}"
  HAS_TEAM || { no_team; return 2; }
  # shellcheck disable=SC2046
  install_apps $(team_apps); local rc=$?
  [ $rc = 0 ] && say "  Nextcloud's first login (user and password) is shown in Umbrel: open Nextcloud's page in the App Store."
  return $rc
}
