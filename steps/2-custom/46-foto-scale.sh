# shellcheck shell=bash
# Installer 2, step "foto_scale": Foto Scale reworked (Send to Immich + Gigapixel Cloud Upscale queue + worker API)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step foto_scale 2 46 "Foto Scale: Send-to-Immich and Gigapixel Cloud Upscale queue"
module_info foto_scale group=apps needs="studio" apps="immich howlesh-foto-scale" desc="Reworks Foto Scale for direct Send-to-Immich plus the persistent Gigapixel Cloud Upscale queue and PC worker API"

check_foto_scale() {
  [ -f "$KIT/foto-scale/Dockerfile" ] \
    && grep -q 'image: harrbor-foto-scale:local' /opt/umbrel/data/app-data/howlesh-foto-scale/docker-compose.yml 2>/dev/null \
    && docker inspect howlesh-foto-scale_web_1 --format '{{.Config.Image}}' 2>/dev/null | grep -qx 'harrbor-foto-scale:local' \
    && echo installed || echo absent
}

step_foto_scale() {
  head1 "${TITLE[foto_scale]}"
  [ -f /opt/umbrel/data/app-data/howlesh-foto-scale/docker-compose.yml ] || {
    warn "Foto Scale app is not installed in Umbrel yet: skipped"
    return 2
  }
  bash "$KIT/foto-scale/install.sh" >>"$LOG_FILE" 2>&1 || {
    bad "could not build or start Foto Scale (see $LOG_FILE)"
    return 1
  }
  ok "Foto Scale rebuilt with Send-to-Immich and Gigapixel Upscale queue"
  return 0
}
