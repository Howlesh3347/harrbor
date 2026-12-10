# shellcheck shell=bash
# Installer 1, step "tunnel": Cloudflare Tunnel connection
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step tunnel 1 50 "Cloudflare Tunnel connection"
module_info tunnel group=cloudflare needs="apps" desc="Connects the server to Cloudflare without opening ports"

check_tunnel() { tunnel_connected && echo installed || echo absent; }

step_tunnel() {
  head1 "${TITLE[tunnel]}"
  app_running cloudflared || { warn "the Cloudflare Tunnel app is not installed yet (step: apps)"; return 2; }
  if tunnel_connected; then ok "the Cloudflare Tunnel app is connected"; return 0; fi
  mkdir -p "$SECRET_DIR" && chmod 700 "$SECRET_DIR"
  if HAS_CF; then
    cf tunnel --token-out "$TUNNEL_TOKEN_FILE" || { bad "could not create or find the tunnel '$TUNNEL_NAME'"; return 1; }
    if set_tunnel_token "$TUNNEL_TOKEN_FILE"; then
      ok "connector token given to the Cloudflare Tunnel app"
      local t=0; until tunnel_connected || [ $t -ge 90 ]; do sleep 5; t=$((t+5)); done
      if tunnel_connected; then ok "the tunnel is connected"; return 0; fi
      warn "not connected yet; if it stays like this, paste the token by hand (below)"
    fi
    say "  Paste this connector token into Umbrel > Cloudflare Tunnel > Settings > Connector token > Save & Restart:"
    say "      (it is secret: it is in $TUNNEL_TOKEN_FILE, readable by root only)"
    echo; cat "$TUNNEL_TOKEN_FILE"; echo; echo
  else
    say "  By hand: Cloudflare > Networking > Tunnels > Create tunnel > Cloudflared > name '$TUNNEL_NAME'."
    say "  Copy the token from the install command, then Umbrel > Cloudflare Tunnel > Settings > Connector token > Save & Restart."
  fi
  say "  (Umbrel's dashboard before the tunnel works: ssh -L 8080:localhost:80 root@$SERVER_IP, then http://localhost:8080)"
  wait_enter
  local t=0; until tunnel_connected || [ $t -ge 90 ]; do sleep 5; t=$((t+5)); done
  tunnel_connected && ok "the tunnel is connected" || { warn "the tunnel is not connected yet; run this step again after pasting the token"; return 2; }
}
