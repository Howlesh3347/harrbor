# shellcheck shell=bash
# Installer 2, step "direct": Cloudflare connects to this server directly instead of through the tunnel
# (ORIGIN_MODE=direct). Puts the only-Cloudflare firewall rules in place (lib/cf-firewall.sh) before the
# "speed" step switches the DNS records over, and reminds you of the Contabo firewall rule.
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step direct 2 48 "Direct connection from Cloudflare (firewall)"
module_info direct group=advanced needs="cloudflare" conf="ORIGIN_MODE" desc="Cloudflare connects straight to the server instead of through the tunnel"

step_direct() {
  head1 "${TITLE[direct]}"
  if [ "${ORIGIN_MODE:-tunnel}" != direct ]; then
    ok "tunnel mode (ORIGIN_MODE=tunnel): Cloudflare reaches the server through the tunnel, nothing to open"
    if iptables -L SERVERKIT-CF -n >/dev/null 2>&1; then
      warn "the only-Cloudflare rules from direct mode are still in place (harmless); remove: bash $KIT/lib/cf-firewall.sh remove"
    fi
    return 0
  fi
  local ports="$STUDIO_PORT $ROUTER_PORT $NC_PORT $OO_PORT"
  WEB_PORTS="$ports" bash "$KIT/lib/cf-firewall.sh" apply || { bad "could not put the firewall rules in place"; return 1; }
  ok "only Cloudflare (and this server) can reach ports $ports"
  cat <<EOF

      Contabo firewall (once): Contabo panel > Network Services > Firewall > your firewall > Add rule
        Inbound, TCP, ports: ${ports// /, }   source: any
        (keep the SSH rule; the rules just applied drop everyone but Cloudflare on these ports)

EOF
  wait_enter
  return 0
}
