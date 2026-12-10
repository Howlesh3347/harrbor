#!/bin/bash
# Server Kit: only Cloudflare may reach the web ports directly.
#
# Used when Cloudflare connects to this server directly ("direct" mode) instead of through the tunnel: the
# Contabo firewall then lets the web ports in, and these rules make sure only Cloudflare's servers (plus this
# server itself and its Docker apps) can use them. Everyone else is dropped, so Cloudflare's protection
# (the office-lockdown rule, caching, the edge Worker) cannot be gone around by visiting the IP address.
#
#   bash cf-firewall.sh apply     put the rules in place (safe to run again; refreshes Cloudflare's list)
#   bash cf-firewall.sh remove    take them out again
#   bash cf-firewall.sh status    show them
#
# Ports: WEB_PORTS (default 8790 8791 8081 5672: Studio, app router, Nextcloud, ONLYOFFICE).
# Ports published by Docker (Umbrel's apps) are filtered in Docker's own DOCKER-USER chain; the others in INPUT.
# A systemd unit (server-kit-cf-firewall.service) re-applies the rules after every boot.
# Run it, don't source it (setup.sh loads lib/*.sh as helpers): sourced, it does nothing.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0 2>/dev/null
set -u
WEB_PORTS="${WEB_PORTS:-8790 8791 8081 5672}"
CHAIN=SERVERKIT-CF
# Cloudflare's published ranges (https://www.cloudflare.com/ips/), used when the live list can't be fetched
FALLBACK4="173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18
190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 104.24.0.0/14
172.64.0.0/13 131.0.72.0/22"
FALLBACK6="2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32 2405:8100::/32 2a06:98c0::/29 2c0f:f248::/32"
# this machine and its Docker networks always pass (the Cloudflare app, Nextcloud talking to ONLYOFFICE, ...)
LOCAL4="127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16"
LOCAL6="::1/128 fc00::/7 fe80::/10"

fetch_ranges() {   # fetch_ranges v4|v6
  local got
  got=$(curl -fsS --max-time 10 "https://www.cloudflare.com/ips-$1" 2>/dev/null | tr -s ' \r\n' ' ')
  if [ "$1" = v4 ] && echo "$got" | grep -qE '^([0-9]+\.){3}[0-9]+/[0-9]+'; then echo "$got"; return; fi
  if [ "$1" = v6 ] && echo "$got" | grep -qE '^[0-9a-f:]+/[0-9]+'; then echo "$got"; return; fi
  if [ "$1" = v4 ]; then echo $FALLBACK4; else echo $FALLBACK6; fi
}

own_ips() { hostname -I 2>/dev/null; }

build_chain() {   # build_chain iptables|ip6tables "<ranges>" "<local>"
  local ipt=$1 r
  $ipt -N "$CHAIN" 2>/dev/null || true
  $ipt -F "$CHAIN"
  for r in $2 $3; do $ipt -A "$CHAIN" -s "$r" -j RETURN; done
  for r in $(own_ips); do
    case "$ipt:$r" in
      iptables:*.*) $ipt -A "$CHAIN" -s "$r" -j RETURN ;;
      ip6tables:*:*) $ipt -A "$CHAIN" -s "$r" -j RETURN ;;
    esac
  done
  $ipt -A "$CHAIN" -j DROP
}

hook() {   # hook iptables|ip6tables add|del
  local ipt=$1 op=$2 p
  local ports; ports=$(echo $WEB_PORTS | tr ' ' ',')
  # programs on the host itself (Studio, the app router)
  if [ "$op" = add ]; then
    $ipt -C INPUT -p tcp -m multiport --dports "$ports" -m conntrack --ctstate NEW -j "$CHAIN" 2>/dev/null \
      || $ipt -I INPUT 1 -p tcp -m multiport --dports "$ports" -m conntrack --ctstate NEW -j "$CHAIN"
  else
    while $ipt -D INPUT -p tcp -m multiport --dports "$ports" -m conntrack --ctstate NEW -j "$CHAIN" 2>/dev/null; do :; done
  fi
  # ports Docker publishes (Umbrel, its apps): Docker rewrites the port before DOCKER-USER, so match the original
  $ipt -L DOCKER-USER -n >/dev/null 2>&1 || return 0
  for p in $WEB_PORTS; do
    if [ "$op" = add ]; then
      $ipt -C DOCKER-USER -p tcp -m conntrack --ctorigdstport "$p" --ctdir ORIGINAL --ctstate NEW -j "$CHAIN" 2>/dev/null \
        || $ipt -I DOCKER-USER 1 -p tcp -m conntrack --ctorigdstport "$p" --ctdir ORIGINAL --ctstate NEW -j "$CHAIN"
    else
      while $ipt -D DOCKER-USER -p tcp -m conntrack --ctorigdstport "$p" --ctdir ORIGINAL --ctstate NEW -j "$CHAIN" 2>/dev/null; do :; done
    fi
  done
}

install_unit() {
  local me; me=$(readlink -f "$0")
  mkdir -p /opt/server-kit/lib
  [ "$me" = /opt/server-kit/lib/cf-firewall.sh ] || cp "$me" /opt/server-kit/lib/cf-firewall.sh
  cat > /etc/systemd/system/server-kit-cf-firewall.service <<EOF
[Unit]
Description=Server Kit: only Cloudflare may reach the web ports
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
Environment=WEB_PORTS=$WEB_PORTS
ExecStart=/bin/bash /opt/server-kit/lib/cf-firewall.sh apply --no-unit

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable server-kit-cf-firewall.service >/dev/null 2>&1
}

case "${1:-status}" in
  apply)
    command -v iptables >/dev/null || { echo "iptables is missing"; exit 1; }
    build_chain iptables "$(fetch_ranges v4)" "$LOCAL4"; hook iptables add
    if command -v ip6tables >/dev/null && ip6tables -L -n >/dev/null 2>&1; then
      build_chain ip6tables "$(fetch_ranges v6)" "$LOCAL6"; hook ip6tables add
    fi
    [ "${2:-}" = --no-unit ] || install_unit
    echo "OK    only Cloudflare (and this server) can reach ports: $WEB_PORTS"
    ;;
  remove)
    for ipt in iptables ip6tables; do
      command -v $ipt >/dev/null || continue
      hook $ipt del
      $ipt -F "$CHAIN" 2>/dev/null; $ipt -X "$CHAIN" 2>/dev/null
    done
    systemctl disable --now server-kit-cf-firewall.service >/dev/null 2>&1
    rm -f /etc/systemd/system/server-kit-cf-firewall.service; systemctl daemon-reload
    echo "OK    Cloudflare-only rules removed"
    ;;
  status)
    for ipt in iptables ip6tables; do
      command -v $ipt >/dev/null || continue
      echo "== $ipt"
      $ipt -L "$CHAIN" -n 2>/dev/null | head -3 && echo "   ($($ipt -L "$CHAIN" -n 2>/dev/null | grep -c RETURN) allowed ranges)"
      $ipt -S INPUT 2>/dev/null | grep "$CHAIN"
      $ipt -S DOCKER-USER 2>/dev/null | grep "$CHAIN"
    done
    ;;
  *) echo "usage: cf-firewall.sh apply|remove|status"; exit 2 ;;
esac
