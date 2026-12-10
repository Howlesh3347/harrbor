# shellcheck shell=bash
# Installer 2 (team office module), step "nextcloud": Nextcloud settings for the team domain
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step nextcloud 2 54 "Nextcloud settings for the team domain"
module_info nextcloud group=team apps="nextcloud" conf="CLOUD_DOMAIN" needs="teamapps" desc="Nextcloud on your team domain"

check_nextcloud() { HAS_TEAM && NC_CONTAINER >/dev/null 2>&1 && occ config:system:get trusted_domains 2>/dev/null | grep -qx "$CLOUD_DOMAIN" && echo installed || echo absent; }

step_nextcloud() {
  head1 "${TITLE[nextcloud]}"
  HAS_TEAM || { no_team; return 2; }
  local c; c=$(NC_CONTAINER) || { warn "Nextcloud is not installed yet: install it from the Umbrel App Store, then run this step again"; return 2; }
  occ status >/dev/null 2>&1 || { bad "Nextcloud is starting or not set up yet (occ does not answer). Wait a minute and try again."; return 1; }
  if occ config:system:get trusted_domains 2>/dev/null | grep -qx "$CLOUD_DOMAIN"; then
    ok "$CLOUD_DOMAIN is already a trusted domain"
  else
    occ config:system:set trusted_domains 10 --value="$CLOUD_DOMAIN" >/dev/null && ok "trusted domain: $CLOUD_DOMAIN" \
      || { bad "could not add $CLOUD_DOMAIN as a trusted domain"; return 1; }
  fi
  local fails=0
  occ config:system:set overwriteprotocol --value=https >/dev/null \
    && ok "overwriteprotocol = https (no login loops behind Cloudflare)" || { bad "could not set overwriteprotocol"; fails=1; }
  occ config:system:set overwrite.cli.url --value="https://$CLOUD_DOMAIN" >/dev/null \
    && ok "overwrite.cli.url = https://$CLOUD_DOMAIN" || { bad "could not set overwrite.cli.url"; fails=1; }
  occ config:app:set files max_chunk_size --value=52428800 >/dev/null \
    && ok "uploads go in 50 MB pieces (Cloudflare refuses single uploads over 100 MB)" || { bad "could not set max_chunk_size"; fails=1; }
  add_occ_alias
  return $fails
}
