# shellcheck shell=bash
# Installer 1, step "apps": Umbrel apps from versions.lock (the Cloudflare tunnel first), without the team office
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step apps 1 40 "Umbrel apps (Cloudflare Tunnel, Immich...)"
module_info apps group=base needs="account" desc="The apps every Harrbor server starts with, from the tested list"

check_apps() { local a; for a in $(wanted_apps); do app_running "$a" || { echo absent; return; }; done; echo installed; }

step_apps() {
  head1 "${TITLE[apps]}"
  # shellcheck disable=SC2046
  install_apps $(wanted_apps); local rc=$?
  [ $rc = 2 ] && [ -t 0 ] && wait_enter
  return $rc
}
