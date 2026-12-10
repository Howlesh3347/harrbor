# shellcheck shell=bash
# Installer 2, step "offsite": the tools the off-site backup needs (kit 2.30: Hetzner Storage Box over SFTP, or S3)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step offsite 2 19 "Off-site backup tools: restic and the SSH client (Hetzner Storage Box or Object Storage)"
module_info offsite group=advanced needs="studio" desc="Nightly encrypted backup of the whole server's data to a Hetzner Storage Box (SFTP) or bucket (S3); connect it in Harrbor backups"

OS_TOOLS="restic ssh ssh-keygen"
OS_STATE="${SERVER_KIT_STATE:-/var/lib/server-kit}"
OS_FOLDER="${UMBREL_DIR:-/opt/umbrel}/data/home/Server Backups"
OS_JOBS="${SERVER_KIT_JOBS_BASE:-/etc/server-kit}"
OS_CROND="${OS_CROND:-/etc/cron.d}"

# kit 2.32: the Server Backups folder (kit 2.13-2.31) is gone; the off-site backup replaces it. Take away
# what older kits left: the folder in Files (only once an off-site backup has finished), its timer job, its state.
os_cleanup_folder() {
  local left="" f
  for f in "$OS_JOBS/jobs.d/server-backups-folder" "${SERVER_KIT_JOBS_STATE:-$OS_STATE/jobs}/server-backups-folder" \
           "$OS_CROND/server-backups-folder" "$OS_STATE/server-backups.json" "$OS_STATE/server-backups.lock" \
           "$OS_STATE/server-backups.pending" "$OS_STATE/server-backups.retired" "$KIT/lib/vault.py"; do
    [ -e "$f" ] && { rm -f "$f"; left="$left x"; }
  done
  for f in "$OS_STATE/kits" "$OS_STATE/installers"; do
    [ -d "$f" ] && { rm -rf "$f"; left="$left x"; }
  done
  if [ -d "$OS_FOLDER" ]; then
    if python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("last_ok") else 1)' "$OS_STATE/offsite/state.json" 2>/dev/null; then
      rm -rf "$OS_FOLDER"; left="$left x"
    else
      warn "Files > Home > Server Backups is from an older kit: it is removed once an off-site backup has finished (run this step again then)"
    fi
  fi
  [ -n "$left" ] && ok "removed what older kits left of the Server Backups folder (the off-site backup replaces it)"
  return 0
}

os_missing() { local t m=""; for t in $OS_TOOLS; do command -v "$t" >/dev/null 2>&1 || m="$m $t"; done; echo "${m# }"; }

check_offsite() { [ -z "$(os_missing)" ] && [ -f "$KIT/lib/offsite.py" ] && echo installed || echo absent; }

step_offsite() {
  head1 "${TITLE[offsite]}"
  [ -f "$KIT/lib/offsite.py" ] || { bad "lib/offsite.py is missing from the kit"; return 1; }
  local miss pk=""
  miss=$(os_missing)
  if [ -n "$miss" ]; then
    case " $miss " in *" restic "*) pk=" restic" ;; esac
    case " $miss " in *" ssh "*|*" ssh-keygen "*) pk="$pk openssh-client" ;; esac
    say "installing:$pk"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q $pk >>"$LOG_FILE" 2>&1 || { bad "could not install$pk (apt-get)"; return 1; }
    miss=$(os_missing)
    [ -z "$miss" ] || { bad "still missing after installing: $miss"; return 1; }
    ok "installed$pk"
  else
    ok "restic and the SSH client are in place"
  fi
  local st
  st=$(python3 "$KIT/lib/offsite.py" state 2>/dev/null | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
if not d.get("connected"): print("not connected yet: connect it in Harrbor backups (Settings > Backups > Hetzner)")
elif d.get("kind")=="storagebox": print("connected to the Storage Box %s; last backup %s" % (d.get("host"), d.get("last_ok") or "not yet"))
else: print("connected to the bucket %s; last backup %s" % (d.get("bucket") or "(test folder)", d.get("last_ok") or "not yet"))' 2>/dev/null)
  [ -n "$st" ] && ok "$st"
  os_cleanup_folder
  return 0
}
