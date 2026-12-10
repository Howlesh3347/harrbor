# shellcheck shell=bash
# Installer 2, step "restore": Your Studio settings and pictures
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step restore 2 20 "Your Studio settings and pictures"
module_info restore group=look needs="studio" desc="Brings back your saved Studio look and pictures"

check_restore() { [ -s /opt/umbrel-studio/data/config.json ] && echo installed || echo absent; }

STUDIO_HOME=/opt/umbrel-studio
step_restore() {
  head1 "${TITLE[restore]}"
  [ -d "$STUDIO_HOME/data" ] || { warn "Studio is not installed yet (step: studio)"; return 2; }
  local src="${STUDIO_RESTORE:-$KIT/studio-data}"
  if [ ! -e "$src" ]; then ok "no saved Studio settings in this kit (keeps what is there; Studio > Backup > Load backup also works)"; return 0; fi
  if [ -s "$STUDIO_HOME/data/config.json" ] && [ -d "$src" ] && python3 -c 'import json,sys; sys.exit(json.load(open(sys.argv[1])) != json.load(open(sys.argv[2])))' "$src/config.json" "$STUDIO_HOME/data/config.json" 2>/dev/null; then
    ok "Studio settings already match the kit"; return 0
  fi
  if [ -s "$STUDIO_HOME/data/config.json" ] && [ -t 0 ]; then
    yesno "Replace this server's Studio settings (wallpapers, themes, icons, layout) with the ones saved in the kit?

A copy of the current ones is kept in $STUDIO_HOME/data-before-restore-<date>." || { say "  kept the current Studio settings"; return 0; }
  fi
  [ -s "$STUDIO_HOME/data/config.json" ] && cp -a "$STUDIO_HOME/data" "$STUDIO_HOME/data-before-restore-$(date +%Y%m%d-%H%M%S)"
  python3 - "$src" "$STUDIO_HOME/data" <<'PY' || { bad "could not read the saved Studio settings"; return 1; }
import base64, json, os, re, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
ok = re.compile(r"^[a-f0-9]{20}\.(jpg|jpeg|png|webp|avif|svg|gif)$")
os.makedirs(os.path.join(dst, "media"), exist_ok=True)
if os.path.isdir(src):                      # studio-data/ from "Download installers": config.json + media/
    cfg = json.load(open(os.path.join(src, "config.json")))
    n = 0
    for f in os.listdir(os.path.join(src, "media")) if os.path.isdir(os.path.join(src, "media")) else []:
        if ok.match(f): shutil.copy2(os.path.join(src, "media", f), os.path.join(dst, "media", f)); n += 1
else:                                       # a Studio backup file (Studio > Backup > Download backup)
    b = json.load(open(src))
    if b.get("kind") != "umbrel-studio-backup": raise SystemExit("not a Studio backup")
    cfg, n = b["config"], 0
    for f, data in (b.get("media") or {}).items():
        if ok.match(f):
            open(os.path.join(dst, "media", f), "wb").write(base64.b64decode(data)); n += 1
tmp = os.path.join(dst, ".config.json.tmp")
json.dump(cfg, open(tmp, "w"), indent=2); os.replace(tmp, os.path.join(dst, "config.json"))
print("  OK    restored Studio settings and %d picture(s)" % n)
PY
  systemctl restart umbrel-studio 2>/dev/null || true
  ok "open the dashboard and press Ctrl+F5 to see them"
}
