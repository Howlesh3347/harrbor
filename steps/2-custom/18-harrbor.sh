# shellcheck shell=bash
# Installer 2, step "harrbor": Harrbor, the dashboard's own apps for Windows and Android (kit 2.33 module)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step harrbor 2 18 "Harrbor apps: build settings, engine choice (Firefox or Chromium) and the 6-hourly rebuild"
module_info harrbor group=advanced needs="studio" desc="Builds Harrbor for Windows and Android on this server (Studio > Apps); engine: Firefox (Gecko) or Chromium; rebuilds when the engine or Harrbor changes"

HB_TOOL() { python3 "$KIT/lib/harrbor.py" "$@"; }

check_harrbor() {
  [ -f "$KIT/lib/harrbor.py" ] && [ -f "$KIT/harrbor/build.sh" ] && [ -f "$KIT/harrbor/android-chromium/MainActivity.java" ] \
    && [ -f "$KIT/harrbor/android-chromium/Bundle.java" ] \
    && [ -f "$KIT/harrbor/windows-chromium/main.js" ] && [ -f "$KIT/harrbor/windows-chromium/bundle.js" ] && echo installed || echo absent
}

step_harrbor() {
  head1 "${TITLE[harrbor]}"
  local miss="" f
  for f in lib/harrbor.py harrbor/build.sh harrbor/android-chromium/MainActivity.java harrbor/android-chromium/Bundle.java \
           harrbor/windows-chromium/main.js harrbor/windows-chromium/bundle.js \
           harrbor/windows-chromium/preload.js harrbor/windows-chromium/launcher.nsi; do
    [ -f "$KIT/$f" ] || miss="$miss $f"
  done
  [ -z "$miss" ] || { bad "missing from the kit:$miss"; return 1; }
  # state also puts the 6-hourly check in the kit's one timer (lib/jobs.py)
  local st
  st=$(HB_TOOL state 2>/dev/null | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
s, st = d.get("settings") or {}, d.get("state") or {}
names = {"gecko": "Firefox (Gecko)", "chromium": "Chromium"}
want, have = s.get("engine", "gecko"), st.get("engine_key", "gecko" if st.get("build") else "")
line = "engine: %s" % names.get(want, want)
if st.get("build"):
    line += "; last build %s with %s %s" % (st["build"], st.get("engine_name", ""), st.get("engine_version", ""))
    if have and have != want: line += " (press Build in Studio > Apps to switch the apps)"
else:
    line += "; not built yet (Studio > Apps > Build)"
print(line)' 2>/dev/null)
  [ -n "$st" ] && ok "$st" || ok "Harrbor's tools are in place (Studio > Apps builds the apps)"
  return 0
}
