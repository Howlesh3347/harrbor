# shellcheck shell=bash
# Installer 1, step "pin": Pin UmbrelOS to the tested version
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step pin 1 25 "Pin UmbrelOS to the tested version"
module_info pin group=base needs="umbrel" desc="Keeps umbrelOS on the version this kit was tested with"

check_pin() { case "$(umbrel_compose_image 2>/dev/null)" in *@sha256:*) echo installed ;; *) echo absent ;; esac; }

step_pin() {
  head1 "${TITLE[pin]}"
  [ -f /opt/umbrel/docker-compose.yml ] && running umbrel || { warn "Umbrel is not running yet (step: umbrel)"; return 2; }
  local want="$UMBREL_IMAGE" cur run_id want_id
  if [ -z "$want" ] || [ "$want" = "dockurr/umbrel:latest" ]; then
    want=$(running_umbrel_digest) || true
    [ -n "$want" ] || { bad "could not read the fingerprint of the running UmbrelOS"; return 1; }
    say "  no tested version in versions.lock: pinning to the one running now"
  fi
  cur=$(umbrel_compose_image)
  if [ "$cur" = "$want" ]; then ok "UmbrelOS is pinned (${UMBREL_VERSION:+$UMBREL_VERSION, }${want#*@})"; return 0; fi
  docker image inspect "$want" >/dev/null 2>&1 || docker pull -q "$want" >>"$LOG_FILE" 2>&1 || { bad "could not download $want"; return 1; }
  run_id=$(docker inspect -f '{{.Image}}' umbrel 2>/dev/null); want_id=$(docker image inspect -f '{{.Id}}' "$want" 2>/dev/null)
  set_compose_image "$want"
  if [ "$run_id" = "$want_id" ]; then
    ok "pinned to the version running now (${want#*@}); nothing restarts"
    say "  (was: $cur)"
    return 0
  fi
  warn "the tested UmbrelOS differs from the one running: switching to it (Umbrel restarts, 2-3 minutes)"
  restart_umbrel && ok "UmbrelOS now runs the tested version" || return 1
}
