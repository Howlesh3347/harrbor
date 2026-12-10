# shellcheck shell=bash
# Installer 2, step "updateguard": the version lock and the update guard (kit 2.29)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step updateguard 2 17 "Version lock and update guard: app updates only with a restore point, tested versions recorded"
module_info updateguard group=advanced needs="studio" desc="App updates (Umbrel's buttons, AI agents) go through a restore point; Updates shows what runs untested"

UG_STUDIO=/opt/umbrel-studio

ug_locks() { local f; for f in "$KIT/versions.lock" /opt/server-kit/versions.lock; do [ -f "$f" ] && echo "$f"; done | sort -u; }

check_updateguard() {
  grep -q "update guard" "$UG_STUDIO/app_router.py" 2>/dev/null && grep -q "apps.update" "$UG_STUDIO/static/studio.js" 2>/dev/null \
    && [ -n "$(ug_locks)" ] && echo installed || echo absent
}

step_updateguard() {
  head1 "${TITLE[updateguard]}"
  [ -f "$UG_STUDIO/app_router.py" ] || { warn "Umbrel Studio is not installed yet (step: studio)"; return 2; }
  grep -q "update guard" "$UG_STUDIO/app_router.py" || { bad "this Studio has no update guard: run the studio step from kit 2.29 or newer"; return 1; }
  local f dv
  [ -n "$(ug_locks)" ] || { bad "no versions.lock in the kit (setup.sh lock makes one)"; return 1; }
  dv=$(docker version --format '{{.Server.Version}}' 2>/dev/null)
  for f in $(ug_locks); do      # the Docker this server runs counts as tested if the lock doesn't say yet
    if ! grep -q '^DOCKER_VERSION=' "$f" && [ -n "$dv" ]; then
      printf '# Docker on the server the kit was tested on (kit 2.29: the update guard compares it)\nDOCKER_VERSION="%s"\n' "$dv" >> "$f"
      ok "Docker $dv recorded as tested in $f"
    fi
  done
  ok "app updates go through a restore point (Umbrel's buttons ask first; AI agents' update_app uses the guard)"
  python3 "$KIT/lib/maintenance.py" lock --text 2>/dev/null | sed 's/^/  /' | tee -a "$LOG_FILE"
  return 0
}
