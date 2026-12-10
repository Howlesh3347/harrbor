# shellcheck shell=bash
# Installer 1, step "umbrel": UmbrelOS (the dashboard)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step umbrel 1 20 "UmbrelOS (the dashboard)"
module_info umbrel group=base needs="base" desc="umbrelOS, the dashboard everything else builds on"

check_umbrel() { running umbrel && echo installed || echo absent; }

step_umbrel() {
  head1 "${TITLE[umbrel]}"
  have docker || { bad "Docker is missing: tick 'Update Ubuntu and install Docker' first"; return 2; }
  mkdir -p /opt/umbrel
  if [ -f /opt/umbrel/docker-compose.yml ]; then
    ok "settings file already there (/opt/umbrel/docker-compose.yml), kept as it is"
  else
    local img="${UMBREL_IMAGE:-dockurr/umbrel:latest}"
    [ "$img" = "dockurr/umbrel:latest" ] && warn "no tested version in versions.lock: using the newest UmbrelOS (pinned right after)"
    cat > /opt/umbrel/docker-compose.yml <<EOF
services:
  umbrel:
    image: $img
    container_name: umbrel
    pid: host
    ports:
      - 80:80
    volumes:
      - /opt/umbrel/data:/data
      - /var/run/docker.sock:/var/run/docker.sock
    restart: always
    stop_grace_period: 1m
EOF
    ok "wrote /opt/umbrel/docker-compose.yml (UmbrelOS ${UMBREL_VERSION:-version} $img)"
  fi
  (cd /opt/umbrel && docker compose up -d >>"$LOG_FILE" 2>&1) || { bad "could not start Umbrel (see $LOG_FILE)"; return 1; }
  local i; for i in $(seq 1 30); do running umbrel && break; sleep 2; done
  running umbrel && ok "Umbrel is running (first start takes 2-3 minutes)" || { bad "Umbrel container is not running: docker logs umbrel"; return 1; }
  return 0
}
