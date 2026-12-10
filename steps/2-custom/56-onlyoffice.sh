# shellcheck shell=bash
# Installer 2 (team office module), step "onlyoffice": Connect Nextcloud to ONLYOFFICE Docs
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step onlyoffice 2 56 "Connect Nextcloud to ONLYOFFICE Docs"
module_info onlyoffice group=team apps="nextcloud onlyoffice-nextcloud" conf="CLOUD_DOMAIN" needs="nextcloud" desc="Opens documents in ONLYOFFICE from Nextcloud"

check_onlyoffice() { HAS_TEAM && NC_CONTAINER >/dev/null 2>&1 && occ app:list 2>/dev/null | grep -qE "^\s*- onlyoffice:" && echo installed || echo absent; }

step_onlyoffice() {
  head1 "${TITLE[onlyoffice]}"
  HAS_TEAM || { no_team; return 2; }
  NC_CONTAINER >/dev/null || { warn "Nextcloud is not installed yet: install it from the Umbrel App Store first"; return 2; }
  OO_CONTAINER >/dev/null || { warn "ONLYOFFICE Docs is not installed yet: install it from the Umbrel App Store first"; return 2; }
  occ status >/dev/null 2>&1 || { bad "Nextcloud does not answer yet; try again in a minute"; return 1; }
  if occ app:list 2>/dev/null | grep -q "documentserver_community"; then
    occ app:remove documentserver_community >/dev/null 2>&1 && ok "removed the built-in Community Document Server (not used)"
  fi
  if occ app:list 2>/dev/null | grep -qE "^\s*- onlyoffice:"; then
    occ app:enable onlyoffice >/dev/null 2>&1; ok "ONLYOFFICE connector app is installed"
  else
    occ app:install onlyoffice >>"$LOG_FILE" 2>&1 && ok "installed the ONLYOFFICE connector app" \
      || { bad "could not install the ONLYOFFICE app (Nextcloud app store unreachable?). Install it in Nextcloud > Apps, then run again."; return 1; }
  fi
  occ config:app:set onlyoffice DocumentServerUrl --value="https://$OFFICE_HOST/" >/dev/null \
    && occ config:app:set onlyoffice DocumentServerInternalUrl --value="http://onlyoffice-nextcloud-documentserver/" >/dev/null \
    && occ config:app:set onlyoffice StorageUrl --value="" >/dev/null \
    && occ config:app:set onlyoffice jwt_secret --value="" >/dev/null \
    || { bad "could not save the ONLYOFFICE settings"; return 1; }
  ok "ONLYOFFICE address https://$OFFICE_HOST/ (internal: http://onlyoffice-nextcloud-documentserver/)"
  if occ list 2>/dev/null | grep -q "onlyoffice:documentserver"; then
    if occ onlyoffice:documentserver --check >>"$LOG_FILE" 2>&1; then ok "Nextcloud can reach the document server"
    else warn "the connection check did not pass yet: open Nextcloud > Administration settings > ONLYOFFICE and click Save"; fi
  fi
  HAS_CF || say "  Also needed (by hand, once): the tunnel route $OFFICE_HOST and the Cloudflare 'office-lockdown' rule (step: cloudflare shows them)."
  return 0
}
