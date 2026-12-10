# shellcheck shell=bash
# Installer 2, step "supercharge": root access for AI agents and Terminal, through Umbrel's own MCP, with your PIN
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step supercharge 2 15 "Supercharge: root tools in Umbrel's AI agents and Terminal, with your PIN"
module_info supercharge group=advanced needs="studio" desc="With your PIN and a timer, Umbrel's AI agents get root tools (commands, files, patches, HTTP file transfer) and its Terminal a server shell"

SC_HOME=/opt/umbrel-studio

check_supercharge() {
  [ -f "$SC_HOME/supercharge.py" ] && [ -x /usr/local/bin/ai-console ] && systemctl is-active --quiet umbrel-app-router 2>/dev/null \
    && echo installed || echo absent
}

step_supercharge() {
  head1 "${TITLE[supercharge]}"
  [ -f "$SC_HOME/app_router.py" ] || { warn "Umbrel Studio is not installed yet (step: studio)"; return 2; }
  local changed=0 f
  for f in supercharge.py ai_console.py; do      # normally put there by the studio step; this brings back a lost one
    if ! cmp -s "$KIT/umbrel-studio/$f" "$SC_HOME/$f"; then
      install -m 644 "$KIT/umbrel-studio/$f" "$SC_HOME/$f" && changed=1
    fi
  done
  chmod 755 "$SC_HOME/ai_console.py"
  if [ "$changed" = 1 ]; then
    systemctl restart umbrel-app-router umbrel-studio >>"$LOG_FILE" 2>&1 || { bad "could not restart the app router (see $LOG_FILE)"; return 1; }
    ok "Supercharge files put back; app router restarted"
  else
    ok "Supercharge already in place"
  fi
  sleep 1
  if journalctl -u umbrel-app-router -n 40 --no-pager 2>/dev/null | grep -q "supercharge not loaded"; then
    bad "the app router could not load supercharge.py (journalctl -u umbrel-app-router)"; return 1
  fi
  say "  Use it: Settings > AI agents. Give your AI the message Umbrel shows (Studio turns its address into https://),"
  say "  then switch Supercharge on there with your PIN. First time: create the PIN there, or run: ai-console set-pin"
  return 0
}
