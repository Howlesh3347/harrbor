# shellcheck shell=bash
# Installer 1, step "account": Your Umbrel account
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step account 1 30 "Your Umbrel account"
module_info account group=base needs="umbrel" desc="Your Umbrel login"

check_account() { running umbrel && uc_works && uc user.exists.query 2>/dev/null | grep -q "^true" && echo installed || echo absent; }

step_account() {
  head1 "${TITLE[account]}"
  running umbrel || { warn "Umbrel is not running yet (step: umbrel)"; return 2; }
  wait_umbrel_web 300 || { bad "the dashboard does not answer yet: docker logs umbrel"; return 1; }
  local t=0; until uc_works || [ $t -ge 120 ]; do sleep 5; t=$((t+5)); done
  if ! uc_works; then
    warn "Umbrel's command line does not answer here; create the account in the browser instead:"
    say "      on your laptop:  ssh -L 8080:localhost:80 root@$SERVER_IP    then open http://localhost:8080"
    wait_enter; return 0
  fi
  if uc user.exists.query | grep -q '^true'; then ok "your Umbrel account already exists"; return 0; fi
  local name pw pw2
  if [ -n "${UMBREL_PASSWORD:-}" ]; then     # unattended: UMBREL_NAME / UMBREL_PASSWORD given in the environment
    name="${UMBREL_NAME:-Umbrel}"; pw="$UMBREL_PASSWORD"; pw2="$pw"
  else
  [ -t 0 ] || { warn "no account yet, and no one here to type a password: run this step again in a terminal"; return 2; }
  name=$(ask "Your name for the Umbrel dashboard (shown as 'Good morning, <name>')" "${UMBREL_NAME:-Talha}") || return 1
  while true; do
    pw=$(ask_secret "Choose your Umbrel password (at least 6 characters; not the server's root password)") || return 1
    pw2=$(ask_secret "Type it again") || return 1
    [ "$pw" = "$pw2" ] && [ ${#pw} -ge 6 ] && break
    msg "The two passwords differ or are shorter than 6 characters. Please try again."
  done
  fi
  if uc user.register.mutate --name "$(jstr "$name")" --password "$(jstr "$pw")" | grep -q '^true'; then ok "Umbrel account created for $name"
  else bad "Umbrel did not accept the account; create it in the browser (ssh -L 8080:localhost:80 root@$SERVER_IP, http://localhost:8080)"; wait_enter; fi
  pw=""; pw2=""
  return 0
}
