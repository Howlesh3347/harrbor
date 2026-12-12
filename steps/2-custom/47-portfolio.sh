# shellcheck shell=bash
# Installer 2, step "portfolio": Harrbor Portfolio Companion (Strategy, Deposit Planner, Drawdown Alerts & Live News inside Wealthfolio)
register_step portfolio 2 47 "Portfolio Strategy: Wealthfolio Companion, Dip Radar & Live News"
module_info portfolio group=apps needs="studio" apps="wealthfolio" desc="Runs Harrbor Portfolio Companion for PKR allocation, 80/20 deposit planning, PSX/BTC/Gold drawdown alerts, live news, and Telegram notifications inside Wealthfolio"

check_portfolio() {
  [ -f "$KIT/portfolio/Dockerfile" ] \
    && docker inspect harrbor-portfolio --format '{{.State.Running}}' 2>/dev/null | grep -qx 'true' \
    && curl -fsS http://127.0.0.1:8095/health >/dev/null 2>&1 \
    && echo installed || echo absent
}

step_portfolio() {
  head1 "${TITLE[portfolio]}"
  [ -d /opt/umbrel/data/app-data/wealthfolio ] || {
    warn "Wealthfolio app is not installed in Umbrel yet: skipped"
    return 2
  }
  bash "$KIT/portfolio/install.sh" >>"$LOG_FILE" 2>&1 || {
    bad "could not build or start Portfolio Companion (see $LOG_FILE)"
    return 1
  }
  ok "Harrbor Portfolio Companion running on internal port 8095"
  return 0
}
