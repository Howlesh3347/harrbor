# shellcheck shell=bash
# Installer 2, step "speed": Cloudflare speed rules, the edge Worker (lib/edge-worker.js) and app addresses
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step speed 2 50 "Cloudflare speed rules, edge Worker and app addresses"
module_info speed group=cloudflare needs="studio cloudflare" secret="cloudflare" desc="Cache rules, the edge Worker and app addresses at Cloudflare"

step_speed() {
  head1 "${TITLE[speed]}"
  render_cloudflare
  if HAS_CF; then
    cf all --studio || { bad "Cloudflare set-up stopped (message above)"; return 1; }
    cf purge || true
    say "  automatic cache check: static files Cloudflare skips but the apps mark public"
    cf autocache || warn "automatic cache check stopped (message above); the other rules are in place"
    # again every 30 minutes if the app list changed, and once a week anyway (quiet when there is nothing to do);
    # kit 2.15: through the kit's one timer (lib/jobs.py)
    if ! python3 "$KIT/lib/jobs.py" add cloudflare-autocache 30 "bash $(kept_kit)/setup.sh autocache --auto >/dev/null 2>&1" \
         --note "Cloudflare automatic cache check" --old-cron /etc/cron.d/server-kit-autocache; then
      printf '%s\n' "# Server Kit: Cloudflare automatic cache check (setup.sh autocache)" \
        "*/30 * * * * root bash $(kept_kit)/setup.sh autocache --auto >/dev/null 2>&1" > /etc/cron.d/server-kit-autocache
      chmod 644 /etc/cron.d/server-kit-autocache
    fi
    ok "automatic cache check scheduled (new apps within 30 minutes, everything weekly)"
    return 0
  fi
  warn "no Cloudflare API token: do these by hand (also in the menu: Show the Cloudflare settings)"
  sed 's/^/      /' "$KIT/cloudflare-ready/1-tunnel-routes.txt"
  sed 's/^/      /' "$KIT/cloudflare-ready/3-speed-rules.txt"
  sed 's/^/      /' "$KIT/cloudflare-ready/4-edge-worker.txt"
  [ -f "$KIT/cloudflare-ready/5-direct.txt" ] && sed 's/^/      /' "$KIT/cloudflare-ready/5-direct.txt"
  wait_enter
  return 0
}
