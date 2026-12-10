# shellcheck shell=bash
# Installer 1, step "cloudflare": Cloudflare routes, DNS and office lock-down
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step cloudflare 1 60 "Cloudflare routes, DNS and office lock-down"
module_info cloudflare group=cloudflare needs="tunnel" secret="cloudflare" desc="Domain routes, DNS, ECH off and the office lock-down rule"

check_cloudflare() { tunnel_connected && getent hosts "$DASH_DOMAIN" >/dev/null 2>&1 && echo installed || echo absent; }

step_cloudflare() {
  head1 "${TITLE[cloudflare]}"
  render_cloudflare
  if HAS_CF; then
    cf all || { bad "Cloudflare set-up stopped (message above)"; return 1; }
    return 0
  fi
  warn "no Cloudflare API token: do these by hand (also in the menu: Show the Cloudflare settings)"
  sed 's/^/      /' "$KIT/cloudflare-ready/1-tunnel-routes.txt"
  HAS_TEAM && sed 's/^/      /' "$KIT/cloudflare-ready/2-office-lockdown.txt"
  wait_enter
  return 0
}
