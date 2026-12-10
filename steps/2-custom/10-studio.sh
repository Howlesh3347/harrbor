# shellcheck shell=bash
# Installer 2, step "studio": Umbrel Studio, app router, app windows, saved copy
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step studio 2 10 "Umbrel Studio, app router, app windows, saved copy"
module_info studio group=look needs="umbrel" desc="Umbrel Studio: the look editor, app addresses and windows, saved copies"

check_studio() { systemctl is-active --quiet umbrel-studio 2>/dev/null && echo installed || echo absent; }

step_studio() {
  head1 "${TITLE[studio]}"
  running umbrel || { warn "Umbrel is not running: tick 'UmbrelOS' first"; return 2; }
  STUDIO_PORT="$STUDIO_PORT" ROUTER_PORT="$ROUTER_PORT" STUDIO_DOMAIN="$DASH_DOMAIN" CLOUD_DOMAIN="$CLOUD_DOMAIN" bash "$KIT/umbrel-studio/install.sh" install 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  [ "${PIPESTATUS[0]}" = 0 ] || { bad "the Studio installer stopped (messages above)"; return 1; }
  bash /opt/umbrel-studio/install.sh autorepair on 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  ok "Studio installed; it puts itself back after Umbrel updates"
  keep_kit_copy && ok "kit kept in /opt/server-kit (for Studio > Backup > Download installers)"
  # kit 2.15: the kit's background jobs run from one timer (lib/jobs.py) instead of a cron file each
  python3 "$KIT/lib/jobs.py" migrate 2>&1 | tee -a "$LOG_FILE" | sed 's/^/  | /'
  say "  Studio's Cloudflare routes and speed rules come with the step: speed"
  return 0
}

keep_kit_copy() {   # a copy of the kit on the server, for Studio's "Download installers" and the scheduled repairs
  [ "$KIT" = /opt/server-kit ] && return 0
  # a fresh copy, so files a newer kit no longer has don't linger; what the server made inside the old copy is kept
  local new; new=$(mktemp -d /opt/server-kit.new.XXXXXX) || return 1
  (cd "$KIT" && tar --exclude=./cloudflare-ready --exclude=./studio-data -cf - .) | (cd "$new" && tar -xf -) || { rm -rf "$new"; return 1; }
  if [ -d /opt/server-kit ]; then
    local k f
    for k in cloudflare-ready studio-data saved-settings.conf; do
      [ -e "/opt/server-kit/$k" ] && [ ! -e "$new/$k" ] && cp -a "/opt/server-kit/$k" "$new/"
    done
    for f in /opt/server-kit/euro-office-helpers/plugins/*/plugins.js; do   # the document plugins' downloaded helper
      [ -f "$f" ] && [ -d "$(dirname "$new/${f#/opt/server-kit/}")" ] && [ ! -e "$new/${f#/opt/server-kit/}" ] && cp "$f" "$new/${f#/opt/server-kit/}"
    done
  fi
  chmod -R go-w "$new" && chmod 755 "$new"
  rm -rf /opt/server-kit.old; [ -d /opt/server-kit ] && mv /opt/server-kit /opt/server-kit.old
  mv "$new" /opt/server-kit && rm -rf /opt/server-kit.old
}
