# shellcheck shell=bash
# Installer 1, step "base": Update Ubuntu and install Docker
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step base 1 10 "Update Ubuntu and install Docker"
module_info base group=base desc="Ubuntu updates, safe defaults and Docker"

check_base() { have docker && echo installed || echo absent; }

step_base() {
  head1 "${TITLE[base]}"
  export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
  local tries=0 APT_OPTS=(-y -qq -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  # a fresh server runs its own automatic update first; wait for it instead of failing
  while apt_busy; do
    [ $tries -eq 0 ] && warn "Ubuntu is busy with its own updates; waiting (up to 15 minutes)..."
    tries=$((tries+1)); [ $tries -gt 90 ] && { bad "apt is still busy after 15 minutes; try again later"; return 1; }
    sleep 10
  done
  apt-get update -qq >>"$LOG_FILE" 2>&1 && apt-get "${APT_OPTS[@]}" upgrade >>"$LOG_FILE" 2>&1 \
    && ok "Ubuntu updated" || { bad "apt update/upgrade failed (see $LOG_FILE)"; return 1; }
  apt-get "${APT_OPTS[@]}" install curl ca-certificates python3 unzip whiptail >>"$LOG_FILE" 2>&1 \
    && ok "tools installed (curl, python3, unzip, whiptail)" || warn "some tools did not install (see $LOG_FILE)"
  if have docker && docker compose version >/dev/null 2>&1; then
    ok "Docker already installed ($(docker --version | cut -d, -f1))"
  else
    say "  ...  installing Docker (about 2 minutes)"
    curl -fsSL https://get.docker.com | sh >>"$LOG_FILE" 2>&1 && ok "Docker installed" || { bad "Docker install failed (see $LOG_FILE)"; return 1; }
  fi
  # a 2 GB swap file: the server has no swap of its own, and a short memory peak (an update, a big photo import)
  # should slow things down for a moment rather than have Linux stop an app
  if swapon --show 2>/dev/null | grep -q .; then ok "swap already on"
  elif fallocate -l 2G /swapfile 2>>"$LOG_FILE" && chmod 600 /swapfile && mkswap /swapfile >>"$LOG_FILE" 2>&1 && swapon /swapfile; then
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    printf 'vm.swappiness=10\n' > /etc/sysctl.d/90-server-kit-swap.conf; sysctl -q -p /etc/sysctl.d/90-server-kit-swap.conf 2>/dev/null
    ok "2 GB swap file on (used only under memory pressure)"
  else warn "could not make a swap file (see $LOG_FILE)"; fi
  # bots guess SSH passwords all day: block an address for 10 minutes after 5 wrong logins (a week if it keeps coming back)
  if apt-get "${APT_OPTS[@]}" install fail2ban >>"$LOG_FILE" 2>&1; then
    cat > /etc/fail2ban/jail.d/server-kit.local <<'JAIL'
# Server Kit: block an address for 10 minutes after 5 wrong SSH logins within 10 minutes;
# addresses that keep coming back are blocked for a week (recidive). Only SSH is watched.
# Locked yourself out? Wait 10 minutes, or from the Contabo console: fail2ban-client set sshd unbanip <your IP>
[DEFAULT]
bantime = 10m
findtime = 10m
maxretry = 5
backend = systemd

[sshd]
enabled = true

[recidive]
enabled = true
logpath = /var/log/fail2ban.log
backend = auto
bantime = 1w
findtime = 1d
maxretry = 5
JAIL
    systemctl enable --now fail2ban >>"$LOG_FILE" 2>&1; systemctl restart fail2ban >>"$LOG_FILE" 2>&1
    ok "fail2ban on: SSH password guessers are blocked"
  else warn "fail2ban did not install (see $LOG_FILE)"; fi
  apt-get clean >/dev/null 2>&1   # downloaded update packages are not needed once installed
  [ -f /var/run/reboot-required ] && warn "Ubuntu asks for a restart: run 'reboot' when this finishes, then log in again."
  return 0
}
